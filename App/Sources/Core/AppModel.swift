import Foundation
import SwiftUI
import UIKit

enum LoadState<T> {
    case idle
    case loading(Double?)
    case ready(T)
    case failed(String)

    var value: T? { if case .ready(let v) = self { return v } else { return nil } }
    var isLoading: Bool { if case .loading = self { return true } else { return false } }
}

enum CatalogSection: Int, CaseIterable { case live = 0, movies = 1, series = 2 }

/// What the full-screen player shows: the item, and for an episode the whole series (⏮ / ⏭, next episode).
struct PlayRequest: Identifiable {
    let id = UUID()
    var item: MediaItem
    var queue: [MediaItem] = []
}

/// The app's state: profiles, lists, favourites, history, resume points and settings.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var profiles: [SourceConfig] = []
    @Published private(set) var activeIndex = 0
    @Published var lang: String { didSet { Prefs.setString("lang", lang) } }
    @Published var ambiance: Ambiance { didSet { Prefs.setString("ambiance", ambiance.rawValue) } }
    @Published private(set) var live: LoadState<Catalog> = .idle
    @Published private(set) var movies: LoadState<Catalog> = .idle
    @Published private(set) var series: LoadState<SeriesCatalog> = .idle
    @Published private(set) var favorites: [FavItem] = []
    @Published private(set) var favIds: Set<String> = []
    @Published private(set) var history: [WatchEntry] = []
    @Published private(set) var recentSeries: [WatchEntry] = []
    @Published private(set) var progress: [String: PlaybackProgress] = [:]
    @Published var sortModes: [Int] { didSet { Prefs.set("sortModes", sortModes) } }
    @Published var endingSec: Int { didSet { Prefs.setInt("endingSec", endingSec) } }
    @Published var audioLang: String { didSet { Prefs.setString("audioLang", audioLang) } }
    @Published var subsLang: String { didSet { Prefs.setString("subsLang", subsLang) } }
    @Published var speed: Double { didSet { Prefs.setDouble("speed", speed) } }
    @Published var notice: String?
    @Published private(set) var account: AccountInfo?
    @Published var nowPlaying: PlayRequest?
    @Published var selectedTab = 0
    /// Screenshot mode (launch arguments from CI): which screen to open.
    let demoScreen: String?

    private var tasks: [CatalogSection: Task<Void, Never>] = [:]
    private var noticeTask: Task<Void, Never>?
    private var seriesInfoCache: [String: (episodes: [Episode], plot: String?)] = [:]
    private var plotCache: [String: String] = [:]

    var s: Strings { lang == "en" ? .en : (lang == "ar" ? .ar : .fr) }
    var isRTL: Bool { lang == "ar" }
    var palette: Palette { Palette.of(ambiance) }
    var activeSource: SourceConfig? { profiles.indices.contains(activeIndex) ? profiles[activeIndex] : nil }

    init() {
        let args = UserDefaults.standard
        if args.bool(forKey: "PTReset") {
            ProfileVault.wipe(); Prefs.wipe(); CatalogCache.clearAll()
        }
        let deviceLang = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "fr"
        lang = Prefs.string("lang", ["fr", "en", "ar"].contains(deviceLang) ? deviceLang : "fr")
        ambiance = Ambiance(rawValue: Prefs.string("ambiance", "auto")) ?? .auto
        sortModes = Prefs.get("sortModes", [Int].self) ?? [0, 0, 0]
        endingSec = Prefs.int("endingSec", 180)
        audioLang = Prefs.string("audioLang")
        subsLang = Prefs.string("subsLang")
        speed = Prefs.double("speed", 1)
        demoScreen = args.string(forKey: "PTScreen")

        profiles = ProfileVault.load()
        activeIndex = min(Prefs.int("activeProfile", 0), max(profiles.count - 1, 0))
        favorites = Prefs.get("favorites", [FavItem].self) ?? []
        favIds = Set(favorites.map(\.id))
        history = Prefs.get("history", [WatchEntry].self) ?? []
        recentSeries = Prefs.get("recentSeries", [WatchEntry].self) ?? []
        let list = Prefs.get("progress", [PlaybackProgress].self) ?? []
        progress = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, b in a.updated > b.updated ? a : b })

        // Screenshot mode: a profile on the local fake server, a forced language / look.
        if let host = args.string(forKey: "PTDemoHost"), profiles.isEmpty {
            profiles = [SourceConfig(type: .xtream, name: "Démo", host: host, username: "demo", password: "demo")]
            ProfileVault.save(profiles)
        }
        if let m3u = args.string(forKey: "PTDemoM3U"), profiles.isEmpty {
            profiles = [SourceConfig(type: .m3u, name: "Démo M3U", m3uUrl: m3u)]
            ProfileVault.save(profiles)
        }
        // "ep:123@170@360": a resume point at 170 s of a 360 s episode (to exercise resume and the next episode).
        if let seed = args.string(forKey: "PTSeedProgress") {
            let p = seed.split(separator: "@").map(String.init)
            if p.count == 3, let pos = Int64(p[1]), let dur = Int64(p[2]) {
                progress[p[0]] = PlaybackProgress(id: p[0], pos: pos * 1000, dur: dur * 1000, updated: nowMillis())
            }
        }
        if let host = args.string(forKey: "PTDemoHost"), favorites.isEmpty {
            // Three favourites from the fake server's invented catalogue, so the stars and the Favoris tab show.
            favorites = [
                FavItem(id: "xt:1001", name: "Lagon Info", url: "\(host)/live/demo/demo/1001.m3u8",
                        logo: "\(host)/img/logo/1001.png", categoryName: "Infos", kind: .live),
                FavItem(id: "mv:5001", name: "Le Dernier Convoi", url: "\(host)/movie/demo/demo/5001.mp4",
                        logo: "\(host)/img/poster/5001.png", categoryName: "Action", kind: .movie),
                FavItem(id: "sr:8001", name: "Brigade du Lagon", url: "", logo: "\(host)/img/poster/8001.png",
                        categoryName: "Séries policières", kind: .series, seriesId: "8001"),
            ]
            favIds = Set(favorites.map(\.id))
            Prefs.set("favorites", favorites)
        }
        if let l = args.string(forKey: "PTLang") { lang = l }
        if let a = args.string(forKey: "PTAmbiance"), let amb = Ambiance(rawValue: a) { ambiance = amb }
        switch demoScreen {
        case "movies", "movie", "search", "moviemkv": selectedTab = 1
        case "series", "seriesdetail", "seriesplayer": selectedTab = 2
        case "favorites": selectedTab = 3
        case "settings": selectedTab = 4
        default: selectedTab = 0
        }

        RunMonitor.install()   // logs the start (version, iOS, model); does nothing if the AppDelegate already did it
        updateLogSecrets()
        if activeSource != nil { AppLog.i("Profil", "Profil actif : \(activeSource!.type == .xtream ? "Xtream" : "M3U")") }
    }

    // MARK: profiles

    func addProfile(_ cfg: SourceConfig) {
        if let i = profiles.firstIndex(where: { $0.sameSource(as: cfg) }) {
            profiles[i] = cfg
            activeIndex = i
        } else {
            profiles.append(cfg)
            activeIndex = profiles.count - 1
        }
        ProfileVault.save(profiles)
        Prefs.setInt("activeProfile", activeIndex)
        AppLog.i("Profil", "Profil ajouté ou mis à jour (\(cfg.type == .xtream ? "Xtream" : "M3U"))")
        profileChanged()
    }

    func setActive(_ i: Int) {
        guard profiles.indices.contains(i), i != activeIndex else { return }
        activeIndex = i
        Prefs.setInt("activeProfile", i)
        AppLog.i("Profil", "Changement de profil")
        profileChanged()
    }

    func removeProfile(_ i: Int) {
        guard profiles.indices.contains(i) else { return }
        CatalogCache.clear(profiles[i].cacheKey)
        profiles.remove(at: i)
        if activeIndex >= profiles.count { activeIndex = max(profiles.count - 1, 0) }
        ProfileVault.save(profiles)
        Prefs.setInt("activeProfile", activeIndex)
        AppLog.i("Profil", "Profil supprimé")
        profileChanged()
    }

    private func profileChanged() {
        for t in tasks.values { t.cancel() }
        tasks = [:]
        live = .idle; movies = .idle; series = .idle; account = nil
        seriesInfoCache = [:]; plotCache = [:]
        updateLogSecrets()
    }

    private func updateLogSecrets() {
        var words: [String] = []
        for p in profiles {
            words += [SourceConfig.hostLabel(p.host), p.username, p.password, SourceConfig.hostLabel(p.m3uUrl)]
            if let h = URL(string: p.base)?.host { words.append(h) }
        }
        AppLog.shared.setSecrets(words)
    }

    /// Checks a new profile before saving it: Xtream credentials accepted, or a playlist with entries.
    nonisolated static func verify(_ cfg: SourceConfig) async -> Bool {
        do {
            if cfg.type == .xtream {
                guard let url = Xtream.api(cfg, nil) else { return false }
                return Xtream.account(try await Net.data(url)).ok
            }
            guard let url = URL(string: cfg.m3uUrl.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
            let data = try await Net.data(url)
            let cat = M3U.parse(String(decoding: data, as: UTF8.self))
            if !cat.items.isEmpty { CatalogCache.write(cfg.cacheKey, "m3u", data) }
            return !cat.items.isEmpty
        } catch {
            AppLog.w("Connexion", "Vérification impossible : \(AppLog.describe(error))")
            return false
        }
    }

    // MARK: lists

    func state(_ sec: CatalogSection) -> LoadState<Catalog> { sec == .live ? live : movies }

    /// Loads a section once (from the disk copy if there is one, then from the server if it is old).
    func ensure(_ sec: CatalogSection) {
        let idle: Bool
        switch sec {
        case .live: if case .idle = live { idle = true } else { idle = false }
        case .movies: if case .idle = movies { idle = true } else { idle = false }
        case .series: if case .idle = series { idle = true } else { idle = false }
        }
        if idle && tasks[sec] == nil { load(sec, force: false) }
    }

    func load(_ sec: CatalogSection, force: Bool) {
        guard let src = activeSource else { return }
        tasks[sec]?.cancel()
        tasks[sec] = Task { [weak self] in await self?.perform(sec, src, force: force) }
    }

    func refreshAll() {
        AppLog.i("Listes", "Actualisation demandée")
        for sec in CatalogSection.allCases { load(sec, force: true) }
    }

    /// « Redémarrer la connexion »: drops every request, empties the lists in memory and loads them again.
    func restartConnection() {
        AppLog.i("Serveur", "Redémarrage de la connexion")
        nowPlaying = nil
        Net.reset()
        profileChanged()
        load(.live, force: false)
        load(.movies, force: false)
        load(.series, force: false)
    }

    private func perform(_ sec: CatalogSection, _ src: SourceConfig, force: Bool) async {
        let start = Date()
        var hadCache = false
        if !force {
            if sec == .series {
                if let c = await Task.detached(priority: .userInitiated, operation: { Self.cachedSeries(src) }).value {
                    series = .ready(c); hadCache = true
                    AppLog.i("Listes", "séries : \(c.series.count) éléments lus depuis la copie locale en \(ms(since: start)) ms")
                    if Date().timeIntervalSince(c.loadedAt) < CatalogCache.maxAge { return }
                }
            } else if let c = await Task.detached(priority: .userInitiated, operation: { Self.cachedCatalog(sec, src) }).value {
                setCatalog(sec, .ready(c)); hadCache = true
                AppLog.i("Listes", "\(name(sec)) : \(c.items.count) éléments lus depuis la copie locale en \(ms(since: start)) ms")
                if Date().timeIntervalSince(c.loadedAt) < CatalogCache.maxAge { return }
            }
        }
        if Task.isCancelled { return }
        if !hadCache { setLoading(sec, nil) }
        let progress: @Sendable (Double) -> Void = { [weak self] pct in
            Task { @MainActor in self?.setProgress(sec, pct) }
        }
        do {
            let netStart = Date()
            if sec == .series {
                let c = try await Self.fetchSeries(src, progress: progress)
                if Task.isCancelled { return }
                series = .ready(c)
                AppLog.i("Listes", "séries : \(c.series.count) éléments téléchargés en \(ms(since: netStart)) ms")
            } else {
                let c = try await Self.fetchCatalog(sec, src, progress: progress)
                if Task.isCancelled { return }
                setCatalog(sec, .ready(c))
                AppLog.i("Listes", "\(name(sec)) : \(c.items.count) éléments téléchargés en \(ms(since: netStart)) ms")
            }
        } catch {
            if Task.isCancelled { return }
            AppLog.w("Listes", "\(name(sec)) : échec du téléchargement (\(AppLog.describe(error)))")
            if !hadCache {
                let msg = s.errorPrefix + ((error as? NetError)?.errorDescription ?? s.cannotConnect)
                if sec == .series { series = .failed(msg) } else { setCatalog(sec, .failed(msg)) }
            }
        }
    }

    private func name(_ sec: CatalogSection) -> String { ["live", "films", "séries"][sec.rawValue] }
    private func ms(since d: Date) -> Int { Int(Date().timeIntervalSince(d) * 1000) }

    private func setCatalog(_ sec: CatalogSection, _ st: LoadState<Catalog>) {
        if sec == .live { live = st } else { movies = st }
    }

    private func setLoading(_ sec: CatalogSection, _ pct: Double?) {
        switch sec {
        case .live: live = .loading(pct)
        case .movies: movies = .loading(pct)
        case .series: series = .loading(pct)
        }
    }

    private func setProgress(_ sec: CatalogSection, _ pct: Double) {
        switch sec {
        case .live: if live.isLoading { live = .loading(pct) }
        case .movies: if movies.isLoading { movies = .loading(pct) }
        case .series: if series.isLoading { series = .loading(pct) }
        }
    }

    nonisolated static func cachedCatalog(_ sec: CatalogSection, _ src: SourceConfig) -> Catalog? {
        let key = src.cacheKey
        if src.type == .m3u {
            if sec != .live { return Catalog(categories: [], items: []) }
            guard let m = CatalogCache.read(key, "m3u") else { return nil }
            return M3U.parse(String(decoding: m.0, as: UTF8.self), loadedAt: m.1)
        }
        let names = sec == .live ? ("live-cats", "live-streams") : ("vod-cats", "vod-streams")
        guard let c = CatalogCache.read(key, names.0), let l = CatalogCache.read(key, names.1) else { return nil }
        if sec == .live { return try? Xtream.liveCatalog(src, cats: c.0, streams: l.0, loadedAt: l.1) }
        return try? Xtream.movieCatalog(src, cats: c.0, streams: l.0, loadedAt: l.1)
    }

    nonisolated static func cachedSeries(_ src: SourceConfig) -> SeriesCatalog? {
        if src.type == .m3u { return SeriesCatalog(categories: [], series: []) }
        guard let c = CatalogCache.read(src.cacheKey, "series-cats"),
              let l = CatalogCache.read(src.cacheKey, "series") else { return nil }
        return try? Xtream.seriesCatalog(cats: c.0, series: l.0, loadedAt: l.1)
    }

    nonisolated static func fetchCatalog(_ sec: CatalogSection, _ src: SourceConfig, progress: @escaping @Sendable (Double) -> Void) async throws -> Catalog {
        let key = src.cacheKey
        if src.type == .m3u {
            if sec != .live { return Catalog(categories: [], items: []) }
            guard let url = URL(string: src.m3uUrl.trimmingCharacters(in: .whitespacesAndNewlines)) else { throw NetError.badAddress }
            let d = try await Net.data(url, progress: progress)
            let cat = M3U.parse(String(decoding: d, as: UTF8.self))
            if cat.items.isEmpty { throw NetError.badData }
            CatalogCache.write(key, "m3u", d)
            return cat
        }
        let a = sec == .live ? ("get_live_categories", "get_live_streams", "live-cats", "live-streams")
                             : ("get_vod_categories", "get_vod_streams", "vod-cats", "vod-streams")
        guard let cu = Xtream.api(src, a.0), let lu = Xtream.api(src, a.1) else { throw NetError.badAddress }
        let c = try await Net.data(cu)
        let l = try await Net.data(lu, progress: progress)
        let cat: Catalog
        if sec == .live { cat = try Xtream.liveCatalog(src, cats: c, streams: l) } else { cat = try Xtream.movieCatalog(src, cats: c, streams: l) }
        CatalogCache.write(key, a.2, c)
        CatalogCache.write(key, a.3, l)
        return cat
    }

    nonisolated static func fetchSeries(_ src: SourceConfig, progress: @escaping @Sendable (Double) -> Void) async throws -> SeriesCatalog {
        if src.type == .m3u { return SeriesCatalog(categories: [], series: []) }
        guard let cu = Xtream.api(src, "get_series_categories"), let lu = Xtream.api(src, "get_series") else { throw NetError.badAddress }
        let c = try await Net.data(cu)
        let l = try await Net.data(lu, progress: progress)
        let cat = try Xtream.seriesCatalog(cats: c, series: l)
        CatalogCache.write(src.cacheKey, "series-cats", c)
        CatalogCache.write(src.cacheKey, "series", l)
        return cat
    }

    // MARK: details

    func seriesInfo(_ series: Series) async -> (episodes: [Episode], plot: String?) {
        if let c = seriesInfoCache[series.id] { return c }
        guard let src = activeSource, let url = Xtream.api(src, "get_series_info", [URLQueryItem(name: "series_id", value: series.id)]) else {
            return ([], nil)
        }
        do {
            let data = try await Net.data(url)
            let info = await Task.detached { Xtream.seriesInfo(src, data) }.value
            AppLog.i("Séries", "Série \(series.id) : \(info.episodes.count) épisodes")
            if !info.episodes.isEmpty { seriesInfoCache[series.id] = info }
            return info
        } catch {
            AppLog.w("Séries", "Épisodes de la série \(series.id) illisibles (\(AppLog.describe(error)))")
            return ([], nil)
        }
    }

    func moviePlot(_ item: MediaItem) async -> String? {
        if let p = plotCache[item.id] { return p }
        guard let src = activeSource, src.type == .xtream, item.id.hasPrefix("mv:") else { return nil }
        let vid = String(item.id.dropFirst(3))
        guard let url = Xtream.api(src, "get_vod_info", [URLQueryItem(name: "vod_id", value: vid)]),
              let data = try? await Net.data(url), let plot = Xtream.vodPlot(data) else { return nil }
        plotCache[item.id] = plot
        return plot
    }

    func loadAccount() async {
        guard let src = activeSource, src.type == .xtream, let url = Xtream.api(src, nil) else { return }
        if let data = try? await Net.data(url) { account = Xtream.account(data).info }
    }

    func episodeItems(_ series: Series, _ episodes: [Episode]) -> [MediaItem] {
        episodes.map { e in
            MediaItem(id: "ep:\(e.id)", name: e.title, url: e.url, logo: e.image.isEmpty ? series.cover : e.image,
                      categoryId: series.categoryId, categoryName: series.name, kind: .episode, seriesId: series.id, ext: e.ext)
        }
    }

    func findSeries(_ id: String) -> Series? { series.value?.series.first { $0.id == id } }

    // MARK: playback

    func play(_ item: MediaItem, queue: [MediaItem] = []) {
        recordOpen(item)
        nowPlaying = PlayRequest(item: item, queue: queue)
    }

    /// History of what was opened (also called by the player for ⏮ / ⏭ and the next episode).
    func recordOpen(_ item: MediaItem) {
        AppLog.i("Lecteur", "Ouverture (\(item.kind.rawValue)) : « \(item.name) » (\(item.id))")
        recordWatch(item.id)
        if item.kind == .episode, !item.seriesId.isEmpty { recordSeriesWatch(item.seriesId) }
    }

    /// A favourite: an episode is opened with its whole series, so ⏮ / ⏭ and the next episode work.
    func playFavorite(_ f: FavItem) async {
        let item = MediaItem(id: f.id, name: f.name, url: f.url, logo: f.logo, categoryName: f.categoryName,
                             kind: f.kind, seriesId: f.seriesId, ext: f.url.urlExtension)
        guard f.kind == .episode else { play(item); return }
        ensure(.series)
        var sr = f.seriesId.isEmpty ? nil : findSeries(f.seriesId)
        if sr == nil, !f.seriesId.isEmpty { sr = Series(id: f.seriesId, name: f.categoryName, cover: f.logo) }
        if sr == nil { sr = series.value?.series.first { $0.name == f.categoryName } }
        if let sr {
            let info = await seriesInfo(sr)
            let q = episodeItems(sr, info.episodes)
            if q.contains(where: { $0.id == f.id }) { play(item, queue: q); return }
        }
        play(item)
    }

    func resumePosition(_ id: String) -> Double? { Self.resumeSeconds(progress[id]) }

    /// Resume only between 10 s from the start and 10 s from the end (else the video starts from the beginning).
    nonisolated static func resumeSeconds(_ p: PlaybackProgress?) -> Double? {
        guard let p, p.dur > 0, p.pos >= 10_000, p.pos < p.dur - 10_000 else { return nil }
        return Double(p.pos) / 1000
    }

    func saveProgress(_ id: String, position: Double, duration: Double) {
        guard duration > 0, position > 0, position.isFinite, duration.isFinite else { return }
        progress[id] = PlaybackProgress(id: id, pos: Int64(position * 1000), dur: Int64(duration * 1000), updated: nowMillis())
        if progress.count > 400 {
            let keep = progress.values.sorted { $0.updated > $1.updated }.prefix(400)
            progress = Dictionary(keep.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        }
        Prefs.set("progress", Array(progress.values))
    }

    private func recordWatch(_ id: String) {
        var e = history.first { $0.id == id } ?? WatchEntry(id: id, last: 0, count: 0)
        e.last = nowMillis(); e.count += 1
        history = [e] + history.filter { $0.id != id }
        if history.count > 100 { history = Array(history.prefix(100)) }
        Prefs.set("history", history)
    }

    private func recordSeriesWatch(_ id: String) {
        var e = recentSeries.first { $0.id == id } ?? WatchEntry(id: id, last: 0, count: 0)
        e.last = nowMillis(); e.count += 1
        recentSeries = [e] + recentSeries.filter { $0.id != id }
        if recentSeries.count > 100 { recentSeries = Array(recentSeries.prefix(100)) }
        Prefs.set("recentSeries", recentSeries)
    }

    func clearHistory(_ sec: CatalogSection) {
        let kind: MediaKind = sec == .live ? .live : (sec == .movies ? .movie : .episode)
        history = history.filter { FavItem.kind(of: $0.id) != kind }
        Prefs.set("history", history)
        if sec == .series { recentSeries = []; Prefs.set("recentSeries", recentSeries) }
        AppLog.i("Historique", "« Récemment regardés » effacé (\(name(sec)))")
    }

    // MARK: favourites

    func isFav(_ id: String) -> Bool { favIds.contains(id) }

    func toggleFav(_ f: FavItem) {
        if let i = favorites.firstIndex(where: { $0.id == f.id }) {
            favorites.remove(at: i)
            show(String(format: s.favRemoved, f.name))
            AppLog.i("Favoris", "Favori retiré : « \(f.name) »")
        } else {
            favorites.insert(f, at: 0)
            show(String(format: s.favAdded, f.name))
            AppLog.i("Favoris", "Favori ajouté : « \(f.name) »")
        }
        favIds = Set(favorites.map(\.id))
        Prefs.set("favorites", favorites)
    }

    func removeFav(_ id: String) {
        guard let f = favorites.first(where: { $0.id == id }) else { return }
        toggleFav(f)
    }

    func fav(of item: MediaItem) -> FavItem {
        FavItem(id: item.id, name: item.name, url: item.url, logo: item.logo, categoryName: item.categoryName,
                kind: item.kind, seriesId: item.seriesId)
    }

    func fav(of sr: Series) -> FavItem {
        FavItem(id: "sr:\(sr.id)", name: sr.name, url: "", logo: sr.cover, categoryName: sr.categoryName, kind: .series, seriesId: sr.id)
    }

    // MARK: notices

    func show(_ text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if !Task.isCancelled { self?.notice = nil }
        }
    }
}
