import SwiftUI

/// Favoris: grouped by kind; tap to play (or open the series), swipe or « Modifier » to remove.
struct FavoritesView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @State private var path: [Series] = []
    @State private var segment = 0          // 0 favourites, 1 downloads (v1.3)
    @ObservedObject private var dm = DownloadManager.shared

    private struct Group: Identifiable {
        let kind: MediaKind
        let title: String
        let items: [FavItem]
        var id: String { kind.rawValue }
    }

    private var groups: [Group] {
        let s = model.s
        let order: [(MediaKind, String)] = [(.live, s.channels), (.movie, s.movies), (.series, s.series), (.episode, s.episodes)]
        return order.compactMap { pair in
            let list = model.favorites.filter { $0.kind == pair.0 }
            return list.isEmpty ? nil : Group(kind: pair.0, title: pair.1, items: list)
        }
    }

    var body: some View {
        let s = model.s
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
            Picker("", selection: $segment) {
                Text(model.t.favoritesTab).tag(0)
                Text(model.t.downloads + (dm.items.isEmpty ? "" : " (\(dm.items.count))")).tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .accessibilityIdentifier("fav-segment")
            SwiftUI.Group {
                if segment == 1 {
                    DownloadsList()
                } else if model.favorites.isEmpty {
                    StateMessage(text: s.favHint, systemImage: "star")
                } else {
                    List {
                        ForEach(groups) { group in
                            Section(group.title) {
                                ForEach(group.items) { f in
                                    FavRow(fav: f, isNew: f.kind == .series && model.newSeries.contains(f.seriesId)) { open(f) }
                                        .swipeActions(edge: .trailing) {
                                            Button(role: .destructive) { model.removeFav(f.id) } label: {
                                                Label(s.favRemove, systemImage: "star.slash")
                                            }
                                        }
                                }
                                .onDelete { idx in
                                    for i in idx { model.removeFav(group.items[i].id) }
                                }
                            }
                        }
                        Text(s.favRemoveHintIOS).font(.footnote).foregroundColor(p.onSurfaceVariant)
                            .listRowBackground(Color.clear)
                    }
                    .listStyle(.insetGrouped)
                }
            }
            }
            .navigationTitle(segment == 1 ? model.t.downloads : s.favorites)
            .onAppear {
                if ["downloads", "downloadplay"].contains(model.demoScreen ?? ""), segment == 0 { segment = 1 }
            }
            .toolbar {
                if segment == 0 && !model.favorites.isEmpty { ToolbarItem(placement: .navigationBarTrailing) { EditButton() } }
            }
            .navigationDestination(for: Series.self) { SeriesDetailView(series: $0) }
            .screenBackground(p)
        }
    }

    private func open(_ f: FavItem) {
        if f.kind == .series {
            model.ensure(.series)
            let sr = model.findSeries(f.seriesId) ?? Series(id: f.seriesId, name: f.name, cover: f.logo, categoryName: f.categoryName)
            path.append(sr)
        } else {
            Task { await model.playFavorite(f) }
        }
    }
}

struct FavRow: View {
    let fav: FavItem
    var isNew = false
    let action: () -> Void
    @Environment(\.palette) private var p

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                RemoteImage(url: fav.logo, systemPlaceholder: icon, contentMode: fav.kind == .live ? .fit : .fill)
                    .frame(width: fav.kind == .live ? 56 : 40, height: fav.kind == .live ? 40 : 60)
                    .background(p.surfaceVariant)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(fav.name).font(.body.weight(.medium)).foregroundColor(p.onSurface).lineLimit(2)
                        if isNew { NewBadge() }
                    }
                    if !fav.categoryName.isEmpty {
                        Text(fav.categoryName).font(.caption).foregroundColor(p.onSurfaceVariant).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: fav.kind == .series ? "chevron.forward" : "play.circle.fill")
                    .font(fav.kind == .series ? .body : .title2).foregroundColor(p.primary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(p.surface)
    }

    private var icon: String {
        switch fav.kind {
        case .live: return "tv"
        case .movie: return "film"
        case .series: return "rectangle.stack"
        case .episode: return "play.rectangle"
        }
    }
}

/// « Nouveau »: new episodes in a favourite series (last_modified changed), until the series is opened.
struct NewBadge: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        Text(model.t.newBadge).font(.caption2.bold()).foregroundColor(p.onPrimary)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(p.primary))
            .accessibilityIdentifier("badge-new")
    }
}
