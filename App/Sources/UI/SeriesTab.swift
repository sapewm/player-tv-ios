import SwiftUI

/// Séries: categories on the side, posters in the main area, then the seasons and episodes of one series.
struct SeriesTab: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @State private var selection: CategorySel? = .all
    @State private var columns: NavigationSplitViewVisibility = .all

    var body: some View {
        let s = model.s
        NavigationSplitView(columnVisibility: $columns) {
            Group {
                switch model.series {
                case .ready(let cat):
                    if cat.series.isEmpty {
                        StateMessage(text: s.noSeries, systemImage: "rectangle.stack")
                    } else {
                        CategoryList(section: .series, categories: cat.categories, selection: $selection)
                    }
                case .failed(let msg):
                    StateMessage(text: msg, systemImage: "wifi.exclamationmark") { model.load(.series, force: true) }
                case .loading(let pct):
                    StateMessage(text: s.loading, percent: pct, loading: true)
                case .idle:
                    StateMessage(text: s.preparing, loading: true)
                }
            }
            .navigationTitle(s.series)
            .screenBackground(p)
        } detail: {
            if let cat = model.series.value, let sel = selection {
                SeriesScreen(catalog: cat, selection: sel).id(sel)
            } else {
                StateMessage(text: s.loading, loading: model.series.isLoading).screenBackground(p)
            }
        }
        .onAppear { model.ensure(.series) }
    }
}

struct SeriesScreen: View {
    let catalog: SeriesCatalog
    let selection: CategorySel
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @State private var query = UserDefaults.standard.string(forKey: "PTQuery") ?? ""
    @State private var items: [Series] = []
    @State private var computed = false
    @State private var path: [Series] = []
    @State private var demoDone = false

    private struct Key: Hashable {
        let loaded: Date, sel: CategorySel, query: String, sort: Int, favs: Int, recents: Int64, excluded: Set<String>
    }

    private var lockedHere: Bool {
        if case .category(let id) = selection { return model.isLocked(.series, id) }
        return false
    }

    var body: some View {
        let s = model.s
        NavigationStack(path: $path) {
            SwiftUI.Group { if lockedHere { LockedCategoryView() } else { content } }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .searchable(text: $query, prompt: String(format: s.searchIn, title))
                .navigationDestination(for: Series.self) { SeriesDetailView(series: $0) }
                .screenBackground(p)
        }
        .task(id: Key(loaded: catalog.loadedAt, sel: selection, query: query, sort: model.sortModes[2],
                      favs: model.favorites.count, recents: model.recentSeries.first?.last ?? 0,
                      excluded: model.excludedCategories(.series))) {
            let recent = model.recentSeries.map(\.id)
            let favs = model.favIds
            let sort = model.sortModes[2]
            let cat = catalog, sel = selection, q = query
            let excluded = model.excludedCategories(.series)
            let result = await Task.detached(priority: .userInitiated) {
                SeriesScreen.filter(cat, sel: sel, query: q, sort: sort, recent: recent, favs: favs, excluded: excluded)
            }.value
            guard !Task.isCancelled else { return }   // a newer search already replaced this one
            items = result
            computed = true
            let wanted = UserDefaults.standard.string(forKey: "PTDemoItem")
            if !demoDone, ["seriesdetail", "seriesplayer"].contains(model.demoScreen ?? ""),
               let first = items.first(where: { $0.id == wanted }) ?? items.first {
                demoDone = true
                path = [first]
            }
        }
    }

    @ViewBuilder private var content: some View {
        let s = model.s
        if !computed {
            StateMessage(text: s.loading, loading: true)
        } else if items.isEmpty {
            StateMessage(text: query.isEmpty ? (selection == .favorites ? s.favHint : s.empty) : s.noResults,
                         systemImage: selection == .favorites ? "star" : "magnifyingglass")
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: UIDevice.current.userInterfaceIdiom == .pad ? 138 : 104), spacing: 14, alignment: .top)],
                          spacing: 18) {
                    ForEach(items) { sr in
                        NavigationLink(value: sr) { SeriesPoster(series: sr) }
                            .buttonStyle(.plain)
                            .contextMenu { FavMenuButton(fav: model.fav(of: sr)) }
                    }
                }
                .padding(14)
            }
        }
    }

    private var title: String {
        let s = model.s
        switch selection {
        case .all: return s.allSeries
        case .recent: return s.recentlyWatched
        case .recentlyAdded: return s.recentlyAdded
        case .favorites: return s.favorites
        case .category(let id): return catalog.categories.first { $0.id == id }?.name ?? s.categories
        }
    }

    nonisolated static func filter(_ cat: SeriesCatalog, sel: CategorySel, query: String, sort: Int,
                                   recent: [String], favs: Set<String>, excluded: Set<String> = []) -> [Series] {
        var base: [Series]
        switch sel {
        case .all:
            base = cat.series
        case .category(let id):
            base = (cat.byCategory[id] ?? []).map { cat.series[$0] }
        case .favorites:
            base = cat.series.filter { favs.contains("sr:\($0.id)") }
        case .recentlyAdded:
            base = Array(cat.series.sorted { $0.added > $1.added }.prefix(300))
        case .recent:
            let order = Dictionary(recent.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
            base = cat.series.filter { order[$0.id] != nil }.sorted { order[$0.id]! < order[$1.id]! }
        }
        let q = Fold.fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        if !q.isEmpty {
            if case .all = sel {
                base = cat.folded.indices.filter { cat.folded[$0].contains(q) }.map { cat.series[$0] }
            } else {
                base = base.filter { Fold.fold($0.name).contains(q) }
            }
        }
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

struct SeriesPoster: View {
    let series: Series
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Color.clear.aspectRatio(2 / 3, contentMode: .fit)
                    .overlay(RemoteImage(url: series.cover, systemPlaceholder: "rectangle.stack"))
                    .clipped()
                if model.isFav("sr:\(series.id)") { FavBadge().padding(6) }
            }
            .overlay(alignment: .topLeading) {
                if model.newSeries.contains(series.id) { NewBadge().padding(6) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            Text(series.name).font(.caption.weight(.semibold)).foregroundColor(p.onSurface).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// One series: synopsis, « Reprendre », seasons and episodes.
struct SeriesDetailView: View {
    let series: Series
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @State private var episodes: [Episode] = []
    @State private var plot: String?
    @State private var loaded = false
    @State private var season = 0
    @State private var demoDone = false

    /// v1.5: an episode plays inside this page (InlinePlayerView, pinned above the page); double touch = full screen.
    private var hostKey: String { "page:sr:\(series.id)" }
    private var inlineHere: PlayerController? { model.inline.flatMap { $0.host == hostKey ? $0 : nil } }

    private func playHere(_ item: MediaItem, _ queue: [MediaItem]) { model.playInline(item, queue: queue, host: hostKey) }

    private var seasons: [Int] { Array(Set(episodes.map(\.season))).sorted() }
    private var seasonEpisodes: [Episode] { episodes.filter { $0.season == season } }
    private var items: [MediaItem] { model.episodeItems(series, episodes) }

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
        .navigationTitle(series.name)
        .navigationBarTitleDisplayMode(.inline)
        .screenBackground(p)
        .onAppear { model.markSeriesSeen(series) }
        .onDisappear {
            if let c = inlineHere, !c.fullscreen { model.stopInline("page de la série quittée") }
        }
        .task {
            let info = await model.seriesInfo(series)
            episodes = info.episodes
            plot = info.plot
            loaded = true
            let items = model.episodeItems(series, episodes)
            // Open on the season of the episode in progress, else the first season.
            if let current = nextUp(items), let e = episodes.first(where: { "ep:\($0.id)" == current.item.id }) {
                season = e.season
            } else {
                season = seasons.first ?? 0
            }
            if !demoDone, model.demoScreen == "seriesplayer", let first = items.first {
                demoDone = true
                model.play(first, queue: items)
            }
            // Screenshots: the first episode inside the page (-PTInline YES), then -PTInlineDemo.
            if !demoDone, model.demoScreen == "seriesdetail", UserDefaults.standard.bool(forKey: "PTInline"),
               model.inline == nil, let first = items.first {
                demoDone = true
                playHere(first, items)
                InlineDemo.run(model)
            }
        }
    }

    private var page: some View {
        let s = model.s
        let all = items
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 18) {
                    Color.clear.aspectRatio(2 / 3, contentMode: .fit).frame(width: 130)
                        .overlay(RemoteImage(url: series.cover, systemPlaceholder: "rectangle.stack"))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 10) {
                        Text(series.name).font(.title2.bold()).foregroundColor(p.onSurface)
                        if !series.categoryName.isEmpty {
                            Text(series.categoryName).font(.subheadline).foregroundColor(p.onSurfaceVariant)
                        }
                        if loaded {
                            Text("\(s.episodes) : \(episodes.count)")
                                .font(.caption).foregroundColor(p.onSurfaceVariant)
                        }
                    }
                }
                VStack(spacing: 10) {
                    if let next = nextUp(all) {
                        Button { playHere(next.item, all) } label: {
                            Label(next.label, systemImage: "play.fill").frame(maxWidth: .infinity).lineLimit(1)
                        }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .accessibilityIdentifier("page-play")
                    }
                    FavToggleButton(fav: model.fav(of: series))
                    if loaded && !seasonEpisodes.isEmpty {
                        DownloadSeasonButton(series: series, episodes: seasonEpisodes)
                    }
                }
                .frame(maxWidth: 520)
                if loaded, model.trailer(for: "sr:\(series.id)") != nil {
                    TrailerButton { model.openTrailer("sr:\(series.id)", name: series.name) }
                }
                if let plot, !plot.isEmpty {
                    Text(plot).font(.body).foregroundColor(p.onSurface)
                }
                if !loaded {
                    HStack { Spacer(); ProgressView(); Spacer() }.padding(.top, 20)
                } else if episodes.isEmpty {
                    Text(s.noEpisodes).foregroundColor(p.onSurfaceVariant)
                } else {
                    if seasons.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(seasons, id: \.self) { n in
                                    Button { season = n } label: {
                                        Text(String(format: s.season, String(n))).font(.subheadline.weight(.semibold))
                                            .padding(.horizontal, 14).padding(.vertical, 8)
                                            .background(Capsule().fill(n == season ? p.primary : p.surfaceVariant))
                                            .foregroundColor(n == season ? p.onPrimary : p.onSurface)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    LazyVStack(spacing: 10) {
                        ForEach(all.indices.filter { episodes[$0].season == season }, id: \.self) { i in
                            EpisodeRow(episode: episodes[i], item: all[i], series: series,
                                       playing: inlineHere?.item.id == all[i].id) { playHere(all[i], all) }
                        }
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The episode to offer: the one in progress, else the one after the last finished, else the first.
    private func nextUp(_ all: [MediaItem]) -> (item: MediaItem, label: String)? {
        guard let first = all.first else { return nil }
        let s = model.s
        let watched = all.enumerated().compactMap { i, it -> (Int, PlaybackProgress)? in
            model.progress[it.id].map { (i, $0) }
        }
        guard let last = watched.max(by: { $0.1.updated < $1.1.updated }) else {
            return (first, "\(s.play) · \(first.name)")
        }
        if last.1.fraction < 0.95, let pos = model.resumePosition(all[last.0].id) {
            return (all[last.0], String(format: s.resumeAt, TimeText.clock(pos)) + " · " + all[last.0].name)
        }
        let n = min(last.0 + (last.1.fraction >= 0.95 ? 1 : 0), all.count - 1)
        return (all[n], "\(s.play) · \(all[n].name)")
    }
}

struct EpisodeRow: View {
    let episode: Episode
    let item: MediaItem
    var series: Series?
    /// v1.5: the episode playing in the page's inline player.
    var playing = false
    let action: () -> Void
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    RemoteImage(url: item.logo, systemPlaceholder: "play.rectangle")
                    Image(systemName: "play.fill").font(.title3).foregroundColor(.white).shadow(radius: 3)
                }
                .frame(width: 112, height: 63)
                .overlay(alignment: .bottom) {
                    if let pr = model.progress[item.id], pr.fraction > 0.01 { ProgressStripe(fraction: pr.fraction) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                Text(episode.title).font(.subheadline.weight(.medium)).foregroundColor(p.onSurface)
                    .lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if playing {
                    Image(systemName: "speaker.wave.2.fill").foregroundColor(p.primary)
                        .accessibilityLabel(model.t.inlineNowPlaying)
                }
                if model.isFav(item.id) { Image(systemName: "star.fill").foregroundColor(p.star) }
                if let series {
                    DownloadButton(id: item.id, make: { DownloadManager.entries(series: series, episodes: [episode]) }, compact: true)
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 12).fill(p.surface))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { FavMenuButton(fav: model.fav(of: item)) }
    }
}

/// « Télécharger la saison »: the episodes of the season shown that are not downloaded yet.
struct DownloadSeasonButton: View {
    let series: Series
    let episodes: [Episode]
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var dm = DownloadManager.shared

    var body: some View {
        let missing = episodes.filter { dm.item("ep:\($0.id)") == nil }
        Button {
            dm.request(DownloadManager.entries(series: series, episodes: missing))
        } label: {
            Label(model.t.downloadSeason + (missing.count < episodes.count ? " (\(missing.count))" : ""),
                  systemImage: "arrow.down.circle").frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered).controlSize(.large)
        .disabled(missing.isEmpty || dm.checking)
        .accessibilityIdentifier("download-season")
    }
}
