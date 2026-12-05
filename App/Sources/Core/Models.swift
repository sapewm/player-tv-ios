import Foundation

/// A saved connection ("profile"): an Xtream Codes account or an M3U playlist.
struct SourceConfig: Codable, Equatable, Hashable {
    enum Kind: String, Codable { case xtream, m3u }
    var type: Kind = .xtream
    var name: String = ""
    var m3uUrl: String = ""
    var host: String = ""
    var username: String = ""
    var password: String = ""
    /// Live container for Xtream: "m3u8" (HLS, read natively by iOS) or "ts" (raw MPEG-TS, read by VLCKit).
    var xtreamExt: String = "m3u8"

    var label: String {
        if !name.trimmingCharacters(in: .whitespaces).isEmpty { return name }
        if type == .xtream { return "\(username) @ \(SourceConfig.hostLabel(host))" }
        return "Playlist M3U"
    }

    static func hostLabel(_ h: String) -> String {
        var s = h.trimmingCharacters(in: .whitespacesAndNewlines)
        for p in ["http://", "https://"] where s.lowercased().hasPrefix(p) { s.removeFirst(p.count) }
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    /// The server address with a scheme and without a trailing slash.
    var base: String {
        var s = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") { s = "http://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    /// Stable key for the on-disk list cache. Never contains the password.
    var cacheKey: String { StableHash.hex("\(type.rawValue)|\(base.lowercased())|\(username)|\(m3uUrl)") }

    /// Same account / playlist (used to update a profile instead of adding a duplicate).
    func sameSource(as o: SourceConfig) -> Bool {
        type == o.type && base.lowercased() == o.base.lowercased() && username == o.username && m3uUrl == o.m3uUrl
    }
}

enum MediaKind: String, Codable { case live, movie, episode, series }

/// A group: an M3U group-title or an Xtream category.
struct Category: Hashable, Identifiable {
    let id: String
    let name: String
}

/// A directly playable item: live channel, movie or episode.
struct MediaItem: Identifiable, Hashable {
    let id: String          // "xt:123" live, "mv:123" movie, "ep:123" episode, "m3u:<hash>" playlist entry
    let name: String
    let url: String
    var logo: String = ""
    var categoryId: String = ""
    var categoryName: String = ""
    var kind: MediaKind = .live
    var added: Int64 = 0
    var seriesId: String = ""
    var ext: String = ""     // container announced by the server (mp4, mkv, ts, m3u8…)
    var epgId: String = ""   // Xtream epg_channel_id (programme guide); empty = no guide for this channel

    /// The same item with another address (engine fallback, local file): every other field kept.
    func with(url newURL: String, ext newExt: String) -> MediaItem {
        var c = MediaItem(id: id, name: name, url: newURL)
        c.logo = logo; c.categoryId = categoryId; c.categoryName = categoryName; c.kind = kind
        c.added = added; c.seriesId = seriesId; c.ext = newExt; c.epgId = epgId
        return c
    }

    /// Xtream stream id ("xt:123" -> "123").
    var streamId: String { id.hasPrefix("xt:") || id.hasPrefix("mv:") || id.hasPrefix("ep:") ? String(id.dropFirst(3)) : id }
}

/// A series: its episodes come from a second call (get_series_info).
struct Series: Identifiable, Hashable {
    let id: String
    let name: String
    var cover: String = ""
    var categoryId: String = ""
    var categoryName: String = ""
    var added: Int64 = 0
}

struct Episode: Identifiable, Hashable {
    let id: String
    let title: String
    let url: String
    let season: Int
    var ext: String = ""
    var image: String = ""
    var num: String = ""         // episode number as the server gives it
    var rawTitle: String = ""    // title without the « S1E2 · » prefix
}

/// One programme of the guide (get_short_epg).
struct Programme: Hashable {
    let title: String
    let start: Date
    let end: Date
}

/// A saved favourite, with enough to show and play it directly.
struct FavItem: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    var url: String
    var logo: String = ""
    var categoryName: String = ""
    var kind: MediaKind = .live
    var seriesId: String = ""

    static func kind(of id: String) -> MediaKind {
        if id.hasPrefix("ep:") { return .episode }
        if id.hasPrefix("sr:") { return .series }
        if id.hasPrefix("mv:") { return .movie }
        return .live
    }
}

/// One line of the watch history ("Récemment regardés").
struct WatchEntry: Codable, Hashable {
    let id: String
    var last: Int64
    var count: Int
}

/// Saved playback position (milliseconds), for resume and the "watched" bar.
struct PlaybackProgress: Codable, Hashable {
    let id: String
    var pos: Int64
    var dur: Int64
    var updated: Int64
    var fraction: Double { dur > 0 ? min(max(Double(pos) / Double(dur), 0), 1) : 0 }
}

/// Lists of one section, with indexes built once off the main thread.
struct Catalog {
    var categories: [Category] = []
    var items: [MediaItem] = []
    /// category id -> indexes into `items`
    var byCategory: [String: [Int]] = [:]
    /// folded (lowercased, no accents) names, same order as `items`, for fast search
    var folded: [String] = []
    var loadedAt: Date = .distantPast

    init() {}
    init(categories: [Category], items: [MediaItem], loadedAt: Date = Date()) {
        self.categories = categories
        self.items = items
        self.loadedAt = loadedAt
        var by: [String: [Int]] = [:]
        var f: [String] = []
        f.reserveCapacity(items.count)
        for (i, it) in items.enumerated() {
            by[it.categoryId, default: []].append(i)
            f.append(Fold.fold(it.name))
        }
        byCategory = by
        folded = f
    }
}

struct SeriesCatalog {
    var categories: [Category] = []
    var series: [Series] = []
    var byCategory: [String: [Int]] = [:]
    var folded: [String] = []
    var loadedAt: Date = .distantPast

    init() {}
    init(categories: [Category], series: [Series], loadedAt: Date = Date()) {
        self.categories = categories
        self.series = series
        self.loadedAt = loadedAt
        var by: [String: [Int]] = [:]
        var f: [String] = []
        f.reserveCapacity(series.count)
        for (i, s) in series.enumerated() {
            by[s.categoryId, default: []].append(i)
            f.append(Fold.fold(s.name))
        }
        byCategory = by
        folded = f
    }
}

/// Xtream account details for « Mon compte ».
struct AccountInfo: Hashable {
    var status: String = ""
    var expiry: Date?
    var maxConnections: String = ""
    var activeConnections: String = ""
}

extension SourceConfig: Identifiable {
    var id: String { cacheKey }
}
