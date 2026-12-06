import SwiftUI

/// What the left column (or the first screen on iPhone) selects.
enum CategorySel: Hashable {
    case all, recent, recentlyAdded, favorites
    case category(String)
}

/// Live and Films: categories on the side, the channels (rows) or the films (posters) in the main area.
struct CatalogTab: View {
    let section: CatalogSection
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    // Screenshots: -PTDemoCategory 12 opens that category (e.g. a locked one).
    @State private var selection: CategorySel? = UserDefaults.standard.string(forKey: "PTDemoCategory").map { CategorySel.category($0) } ?? CategorySel.all
    @State private var columns: NavigationSplitViewVisibility = .all

    var body: some View {
        let s = model.s
        NavigationSplitView(columnVisibility: $columns) {
            Group {
                switch model.state(section) {
                case .ready(let cat):
                    CategoryList(section: section, categories: cat.categories, selection: $selection)
                case .failed(let msg):
                    StateMessage(text: msg, systemImage: "wifi.exclamationmark") { model.load(section, force: true) }
                case .loading(let pct):
                    StateMessage(text: s.loading, percent: pct, loading: true)
                case .idle:
                    StateMessage(text: s.preparing, loading: true)
                }
            }
            .navigationTitle(section == .live ? s.live : s.movies)
            .screenBackground(p)
        } detail: {
            if let cat = model.state(section).value, let sel = selection {
                ItemsScreen(section: section, catalog: cat, selection: sel)
                    .id(sel)
            } else {
                StateMessage(text: model.s.loading, loading: model.state(section).isLoading)
                    .screenBackground(p)
            }
        }
        .onAppear { model.ensure(section) }
    }
}

struct CategoryList: View {
    let section: CatalogSection
    let categories: [Category]
    @Binding var selection: CategorySel?
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @State private var filter = ""

    var body: some View {
        let s = model.s
        List(selection: $selection) {
            Section {
                row(.all, section == .live ? s.allChannels : (section == .movies ? s.allMovies : s.allSeries), "square.grid.2x2")
                row(.recent, s.recentlyWatched, "clock.arrow.circlepath")
                if section != .live { row(.recentlyAdded, s.recentlyAdded, "sparkles") }
                row(.favorites, s.favorites, "star")
            }
            Section(s.categories) {
                if categories.count > 12 {
                    HStack(spacing: 8) {
                        Image(systemName: "line.3.horizontal.decrease.circle").foregroundColor(p.onSurfaceVariant)
                        TextField(s.filterCategories, text: $filter)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        if !filter.isEmpty {
                            Button { filter = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(p.onSurfaceVariant) }
                                .buttonStyle(.plain)
                        }
                    }
                    .listRowBackground(p.surface)
                }
                ForEach(filtered.filter { model.catMode(section, $0.id) != 1 }) { c in
                    row(.category(c.id), c.name, model.catMode(section, c.id) == 2 ? (model.categoriesUnlocked ? "lock.open" : "lock.fill") : nil)
                }
            }
        }
        .listStyle(.sidebar)
    }

    private var filtered: [Category] {
        let q = Fold.fold(filter.trimmingCharacters(in: .whitespaces))
        return q.isEmpty ? categories : categories.filter { Fold.fold($0.name).contains(q) }
    }

    private func row(_ sel: CategorySel, _ title: String, _ icon: String?) -> some View {
        NavigationLink(value: sel) {
            if let icon { Label(title, systemImage: icon) } else { Text(title).lineLimit(2) }
        }
        .listRowBackground(selection == sel ? p.selectedFill : p.surface)
    }
}

/// The items of one selection, filtered by the search field and sorted as chosen in Réglages.
/// Filtering and sorting run off the main thread (a section can hold 70 000 films).
struct ItemsScreen: View {
    let section: CatalogSection
    let catalog: Catalog
    let selection: CategorySel
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @State private var query = UserDefaults.standard.string(forKey: "PTQuery") ?? ""
    @State private var items: [MediaItem] = []
    @State private var computed = false
    @State private var path: [MediaItem] = []
    @State private var demoDone = false

    private struct Key: Hashable {
        let loaded: Date, sel: CategorySel, query: String, sort: Int, favs: Int, recents: Int64, excluded: Set<String>
    }

    private var lockedHere: Bool {
        if case .category(let id) = selection { return model.isLocked(section, id) }
        return false
    }

    var body: some View {
        let s = model.s
        NavigationStack(path: $path) {
            SwiftUI.Group { if lockedHere { LockedCategoryView() } else { content } }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .searchable(text: $query, prompt: String(format: s.searchIn, title))
                .navigationDestination(for: MediaItem.self) { MovieDetailView(item: $0) }
                .screenBackground(p)
        }
        .task(id: Key(loaded: catalog.loadedAt, sel: selection, query: query, sort: model.sortModes[section.rawValue],
                      favs: model.favorites.count, recents: model.history.first?.last ?? 0,
                      excluded: model.excludedCategories(section))) {
            let recentIds = model.history.map(\.id)
            let favs = model.favIds
            let sort = model.sortModes[section.rawValue]
            let cat = catalog, sel = selection, q = query
            let excluded = model.excludedCategories(section)
            let result = await Task.detached(priority: .userInitiated) {
                ItemsScreen.filter(cat, sel: sel, query: q, sort: sort, recent: recentIds, favs: favs, excluded: excluded)
            }.value
            guard !Task.isCancelled else { return }   // a newer search already replaced this one
            items = result
            computed = true
            runDemo()
        }
    }

    @ViewBuilder private var content: some View {
        let s = model.s
        if !computed {
            StateMessage(text: s.loading, loading: true)
        } else if items.isEmpty {
            StateMessage(text: query.isEmpty ? (selection == .favorites ? s.favHint : s.empty) : s.noResults,
                         systemImage: selection == .favorites ? "star" : "magnifyingglass")
        } else if section == .live {
            List(items) { item in ChannelRow(item: item, queue: items) }
                .listStyle(.plain)
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: UIDevice.current.userInterfaceIdiom == .pad ? 138 : 104), spacing: 14, alignment: .top)],
                          spacing: 18) {
                    ForEach(items) { item in
                        NavigationLink(value: item) { PosterCell(item: item) }
                            .buttonStyle(.plain)
                            .contextMenu { FavMenuButton(fav: model.fav(of: item)) }
                    }
                }
                .padding(14)
            }
        }
    }

    private var title: String {
        let s = model.s
        switch selection {
        case .all: return section == .live ? s.allChannels : s.allMovies
        case .recent: return s.recentlyWatched
        case .recentlyAdded: return s.recentlyAdded
        case .favorites: return s.favorites
        case .category(let id): return catalog.categories.first { $0.id == id }?.name ?? s.categories
        }
    }

    private func runDemo() {
        guard !demoDone, let screen = model.demoScreen else { return }
        demoDone = true
        let wanted = UserDefaults.standard.string(forKey: "PTDemoItem")
        if screen == "movie", section == .movies, let first = items.first(where: { $0.id == wanted }) ?? items.first {
            path = [first]
            // Screenshot of the confirmation (size, time at the chosen speed, room).
            if UserDefaults.standard.string(forKey: "PTDemoDownload") == "ask" {
                DownloadManager.shared.request([DownloadManager.entry(movie: first)])
            }
        }
        if screen == "player", section == .live, let first = items.first { model.play(first, queue: items) }
        // A Matroska film: played by VLC (AVPlayer can't), to check that path in the screenshots and the log.
        if screen == "moviemkv", section == .movies, let mkv = items.first(where: { $0.ext == "mkv" }) { model.play(mkv) }
    }

    nonisolated static func filter(_ cat: Catalog, sel: CategorySel, query: String, sort: Int,
                                   recent: [String], favs: Set<String>, excluded: Set<String> = []) -> [MediaItem] {
        var base: [MediaItem]
        switch sel {
        case .all:
            base = cat.items
        case .category(let id):
            base = (cat.byCategory[id] ?? []).map { cat.items[$0] }
        case .favorites:
            base = cat.items.filter { favs.contains($0.id) }
        case .recentlyAdded:
            base = Array(cat.items.sorted { $0.added > $1.added }.prefix(300))
        case .recent:
            let order = Dictionary(recent.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
            base = cat.items.filter { order[$0.id] != nil }.sorted { order[$0.id]! < order[$1.id]! }
        }
        let q = Fold.fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        if !q.isEmpty {
            if case .all = sel {
                base = cat.folded.indices.filter { cat.folded[$0].contains(q) }.map { cat.items[$0] }
            } else {
                base = base.filter { Fold.fold($0.name).contains(q) }
            }
        }
        // Hidden categories, and locked ones before the PIN, stay out of « Toutes », the search, the recents…
        var inCategory = false
        if case .category = sel { inCategory = true }
        if !excluded.isEmpty && !inCategory { base = base.filter { !excluded.contains($0.categoryId) } }
        switch sort {
        case 1: base.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case 2: base.sort { $0.name.localizedStandardCompare($1.name) == .orderedDescending }
        default: break
        }
        return base
    }
}

/// A live channel: tap to play, long press (or swipe) for the favourites.
struct ChannelRow: View {
    let item: MediaItem
    var queue: [MediaItem] = []
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var epg = EPGStore.shared
    @Environment(\.palette) private var p

    var body: some View {
        Button { model.play(item, queue: queue) } label: {
            HStack(spacing: 12) {
                RemoteImage(url: item.logo, systemPlaceholder: "tv", contentMode: .fit)
                    .frame(width: 56, height: 40)
                    .background(p.surfaceVariant)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).font(.body.weight(.medium)).foregroundColor(p.onSurface).lineLimit(2)
                    if let now = epg.nowNext(item.id).now {
                        Text(model.t.epgNow(now.title, EPGStore.clock(now.start), EPGStore.clock(now.end)))
                            .font(.caption).foregroundColor(p.primary).lineLimit(1)
                            .accessibilityIdentifier("row-epg")
                    } else if !item.categoryName.isEmpty {
                        Text(item.categoryName).font(.caption).foregroundColor(p.onSurfaceVariant).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if model.isFav(item.id) { Image(systemName: "star.fill").foregroundColor(p.star) }
                Image(systemName: "play.circle.fill").font(.title2).foregroundColor(p.primary)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(p.surface)
        .onAppear { EPGStore.shared.appeared(item) }
        .onDisappear { EPGStore.shared.disappeared(item) }
        .contextMenu { FavMenuButton(fav: model.fav(of: item)) }
        .swipeActions(edge: .trailing) {
            Button { model.toggleFav(model.fav(of: item)) } label: {
                Label(model.isFav(item.id) ? model.s.removeFav : model.s.addFav, systemImage: model.isFav(item.id) ? "star.slash" : "star")
            }
            .tint(p.star)
        }
    }
}

struct PosterCell: View {
    let item: MediaItem
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Color.clear.aspectRatio(2 / 3, contentMode: .fit)
                    .overlay(RemoteImage(url: item.logo))
                    .clipped()
                if model.isFav(item.id) { FavBadge().padding(6) }
            }
            .overlay(alignment: .bottom) {
                if let pr = model.progress[item.id], pr.fraction > 0.01 { ProgressStripe(fraction: pr.fraction) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            Text(item.name).font(.caption.weight(.semibold)).foregroundColor(p.onSurface).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct FavMenuButton: View {
    let fav: FavItem
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let isFav = model.isFav(fav.id)
        Button { model.toggleFav(fav) } label: {
            Label(isFav ? model.s.removeFav : model.s.addFav, systemImage: isFav ? "star.slash" : "star")
        }
    }
}

/// A film: synopsis, resume or play from the start, favourite.
/// v1.5: ▶ plays the film inside the page (InlinePlayerView, pinned above the page); double touch = full screen.
struct MovieDetailView: View {
    let item: MediaItem
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @State private var plot: String?
    @State private var loadedPlot = false
    @State private var demoDone = false

    private var hostKey: String { "page:\(item.id)" }
    /// The inline player of this page, if it is the one playing.
    private var inlineHere: PlayerController? { model.inline.flatMap { $0.host == hostKey ? $0 : nil } }

    private func playHere() { model.playInline(item, host: hostKey) }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                if let ctl = inlineHere {
                    InlinePlayerView(ctl: ctl, maxHeight: geo.size.height * 0.5)
                    InlineHint()
                }
                page
            }
        }
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .screenBackground(p)
        .task {
            if !demoDone, model.demoScreen == "movie", UserDefaults.standard.bool(forKey: "PTInline"), model.inline == nil {
                demoDone = true
                playHere()
                InlineDemo.run(model)
            }
            plot = await model.moviePlot(item)
            loadedPlot = true
        }
        .onDisappear {
            // Page left (back, other tab, other category): the inline video stops. Not when it is the full screen
            // of this same player that covers the page.
            if let c = inlineHere, !c.fullscreen { model.stopInline("page du film quittée") }
        }
    }

    private var page: some View {
        let s = model.s
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 18) {
                    Color.clear.aspectRatio(2 / 3, contentMode: .fit).frame(width: 150)
                        .overlay(RemoteImage(url: item.logo)).clipShape(RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 10) {
                        Text(item.name).font(.title2.bold()).foregroundColor(p.onSurface)
                        if !item.categoryName.isEmpty {
                            Text(item.categoryName).font(.subheadline).foregroundColor(p.onSurfaceVariant)
                        }
                        if let pr = model.progress[item.id], pr.fraction > 0.01 {
                            ProgressStripe(fraction: pr.fraction).frame(width: 140).clipShape(Capsule())
                        }
                        let ext = item.ext.isEmpty ? item.url.urlExtension : item.ext
                        if !ext.isEmpty {
                            Text(ext.uppercased()).font(.caption2.bold()).padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Capsule().stroke(p.onSurfaceVariant.opacity(0.6))).foregroundColor(p.onSurfaceVariant)
                        }
                    }
                }
                VStack(spacing: 10) {
                    if let ctl = inlineHere {
                        Button { model.showFullscreen(ctl) } label: {
                            Label(model.t.inlineFullscreen, systemImage: "arrow.up.left.and.arrow.down.right").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .accessibilityIdentifier("page-fullscreen")
                    } else if let resume = model.resumePosition(item.id) {
                        Button { playHere() } label: {
                            Label(String(format: s.resumeAt, TimeText.clock(resume)), systemImage: "play.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .accessibilityIdentifier("page-play")
                        Button {
                            model.saveProgress(item.id, position: 0.001, duration: 1)
                            playHere()
                        } label: {
                            Label(s.playFromStart, systemImage: "arrow.counterclockwise").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered).controlSize(.large)
                        .accessibilityIdentifier("page-play-start")
                    } else {
                        Button { playHere() } label: {
                            Label(s.play, systemImage: "play.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .accessibilityIdentifier("page-play")
                    }
                    FavToggleButton(fav: model.fav(of: item))
                    if item.kind == .movie {
                        DownloadButton(id: item.id, make: { [DownloadManager.entry(movie: item)] })
                    }
                }
                .frame(maxWidth: 520)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(s.info).font(.headline).foregroundColor(p.onSurface)
                        Spacer()
                        if loadedPlot, model.trailer(for: item.id) != nil {
                            TrailerButton { model.openTrailer(item.id, name: item.name) }
                        }
                    }
                    if let plot {
                        Text(plot).font(.body).foregroundColor(p.onSurface)
                    } else {
                        Text(loadedPlot ? s.noDesc : s.loading).font(.body).foregroundColor(p.onSurfaceVariant)
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Under the inline video: how to reach the controls and the full screen.
struct InlineHint: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        Text(model.t.inlineHint).font(.caption).foregroundColor(p.onSurfaceVariant).lineLimit(2)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .accessibilityIdentifier("inline-hint")
    }
}

struct FavToggleButton: View {
    let fav: FavItem
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let isFav = model.isFav(fav.id)
        Button { model.toggleFav(fav) } label: {
            Label(isFav ? model.s.removeFav : model.s.addFav, systemImage: isFav ? "star.fill" : "star").frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered).controlSize(.large)
    }
}

/// « ▶ Bande-annonce »: offered next to the description when the server gives a youtube_trailer; opens YouTube.
struct TrailerButton: View {
    let action: () -> Void
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        Button(action: action) {
            Label(model.t.trailer, systemImage: "play.rectangle.fill").font(.subheadline.bold())
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Capsule().fill(p.surfaceVariant))
                .foregroundColor(p.onSurface)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("trailer")
    }
}
