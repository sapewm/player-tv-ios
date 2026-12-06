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
/// v1.5: `shared` is the inline player of a film or episode page going full screen (double tap): the same
/// controller, so the same stream, position and pause state (one connection on the account).
struct PlayRequest: Identifiable {
    let id = UUID()
    var item: MediaItem
    var queue: [MediaItem] = []
    var shared: PlayerController?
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
    @Published var audioLang: String { didSet { Prefs.setString("audioLang", audioLang); DownloadManager.shared.audioLang = audioLang } }
    @Published var subsLang: String { didSet { Prefs.setString("subsLang", subsLang) } }
    @Published var speed: Double { didSet { Prefs.setDouble("speed", speed) } }
    /// Subtitles look (Réglages): size 0 small … 3 very large, background 0 none, 1 shadow, 2 opaque.
    @Published var subsSize: Int { didSet { Prefs.setInt("subsSize", subsSize); AppLog.i("Réglages", "Taille des sous-titres : \(subsSize)") } }
    @Published var subsBg: Int { didSet { Prefs.setInt("subsBg", subsBg); AppLog.i("Réglages", "Fond des sous-titres : \(subsBg)") } }
    /// Picture format of the player, kept from one video to the next.
    @Published var aspectMode: String { didSet { Prefs.setString("aspectMode", aspectMode) } }
    /// Categories hidden (1) or locked (2), per profile: "<section>:<category id>".
    @Published private(set) var catModes: [String: Int] = [:]
    /// Locked categories opened with the PIN until the app goes to the background.
    @Published private(set) var categoriesUnlocked = false
    @Published private(set) var hasPin: Bool
    /// Favourite series with new episodes since they were last opened.
    @Published private(set) var newSeries: Set<String> = []
    /// Live: the channel watched before the current one (« Chaîne précédente »).
    @Published private(set) var previousLive: MediaItem?
    private var currentLive: MediaItem?
    private var trailers: [String: String] = [:]
    @Published var notice: String?
    @Published private(set) var account: AccountInfo?
    @Published var nowPlaying: PlayRequest?
    /// v1.5: the player inside a film or episode page (one at a time: one stream on the account).
    @Published private(set) var inline: PlayerController?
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
        subsSize = Prefs.int("subsSize", 1)
        subsBg = Prefs.int("subsBg", 1)
        aspectMode = Prefs.string("aspectMode", "fit")
        hasPin = !Prefs.string("pinHash").isEmpty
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
        case "favorites", "downloads", "downloadplay": selectedTab = 3
        case "settings", "categories": selectedTab = 4
        default: selectedTab = 0
        }

        if let pin = args.string(forKey: "PTSeedPin"), pin.count == 4 { Prefs.setString("pinHash", Self.pinHash(pin)); hasPin = true }

        RunMonitor.install()   // logs the start (version, iOS, model); does nothing if the AppDelegate already did it
        // v1.4: remote activation (device code, relay address) — after -PTReset, which also clears the code.
        RelayClient.shared.logStart()
        loadProfileState()
        if let lock = args.string(forKey: "PTSeedLock") {
            // "0:1,1:12": categories locked for the screenshots (section:category id).
            for pair in lock.split(separator: ",") { catModes[String(pair)] = 2 }
            Prefs.set("catModes-\(activeSource?.cacheKey ?? "")", catModes)
        }
        DownloadManager.shared.audioLang = audioLang
        logActiveProfile()
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                guard let m = AppModel.current, m.categoriesUnlocked else { return }
                m.categoriesUnlocked = false
                AppLog.i("Catégories", "Appli en arrière-plan : catégories verrouillées à nouveau")
            }
        }
        AppModel.current = self
    }

    private var demoDownloadDone = false

    /// Screenshot runs: -PTDemoDownload go:5001,5002 downloads those films (confirmation accepted).
    private func runDemoDownload(_ c: Catalog) {
        guard !demoDownloadDone, let arg = UserDefaults.standard.string(forKey: "PTDemoDownload"), arg.hasPrefix("go:") else { return }
        demoDownloadDone = true
        let ids = arg.dropFirst(3).split(separator: ",").map { "mv:\($0)" }
        let entries = ids.compactMap { id in c.items.first { $0.id == id } }.map(DownloadManager.entry(movie:))
        AppLog.i("Téléchargement", "Démo des captures : \(entries.count) film(s) demandés")
        DownloadManager.shared.autoConfirm = true
        DownloadManager.shared.request(entries)
    }

    /// The model of the running app (for notification handlers).
    static weak var current: AppModel?

    var t: Tx { Tx(lang: lang) }

    /// « Profil actif : Xtream — serveur …, utilisateur …, mot de passe … » (v1.3, asked by the user).
    private func logActiveProfile() {
        if let src = activeSource { AppLog.i("Profil", AppLog.profileLine(src)) }
    }

    /// Per-profile state: hidden / locked categories, series seen (new-episode badge), guide source.
    private func loadProfileState() {
        let key = activeSource?.cacheKey ?? ""
        catModes = Prefs.get("catModes-\(key)", [String: Int].self) ?? [:]
        newSeries = Set(Prefs.get("seriesNew-\(key)", [String].self) ?? [])
        EPGStore.shared.reset(activeSource)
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
        logActiveProfile()
    }

    func setActive(_ i: Int) {
        guard profiles.indices.contains(i), i != activeIndex else { return }
        activeIndex = i
        Prefs.setInt("activeProfile", i)
        AppLog.i("Profil", "Changement de profil")
        profileChanged()
        logActiveProfile()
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
        stopInline("profil changé")
        for t in tasks.values { t.cancel() }
        tasks = [:]
        live = .idle; movies = .idle; series = .idle; account = nil
        seriesInfoCache = [:]; plotCache = [:]; trailers = [:]
        previousLive = nil; currentLive = nil
        loadProfileState()
    }

    /// A profile typed in the form or received from the relay: checked, then saved and made active (the old one
    /// replaced when the form was editing it). False when the check failed.
    func verifyAndAdd(_ cfg: SourceConfig, replacing editing: SourceConfig? = nil) async -> Bool {
        AppLog.i("Connexion", "Vérification d'un profil \(cfg.type == .xtream ? "Xtream" : "M3U")")
        guard await Self.verify(cfg) else {
            AppLog.w("Connexion", "Profil refusé")
            return false
        }
        if let e = editing, let i = profiles.firstIndex(of: e), !e.sameSource(as: cfg) {
            removeProfile(i)
        }
        addProfile(cfg)
        AppLog.i("Connexion", "Profil accepté")
        return true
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
        // -PTForceRefresh (screenshots): the first load goes to the server even with a fresh disk copy.
        if idle && tasks[sec] == nil { load(sec, force: UserDefaults.standard.bool(forKey: "PTForceRefresh")) }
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
        stopInline("redémarrage de la connexion")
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
                    checkNewEpisodes(c)
                    if Date().timeIntervalSince(c.loadedAt) < CatalogCache.maxAge { return }
                }
            } else if let c = await Task.detached(priority: .userInitiated, operation: { Self.cachedCatalog(sec, src) }).value {
                setCatalog(sec, .ready(c)); hadCache = true
                if sec == .movies { runDemoDownload(c) }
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
                checkNewEpisodes(c)
            } else {
                let c = try await Self.fetchCatalog(sec, src, progress: progress)
                if Task.isCancelled { return }
                setCatalog(sec, .ready(c))
                AppLog.i("Listes", "\(name(sec)) : \(c.items.count) éléments téléchargés en \(ms(since: netStart)) ms")
                if sec == .movies { runDemoDownload(c) }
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
            if let tr = Xtream.seriesTrailer(data) { trailers["sr:\(series.id)"] = tr }
            AppLog.i("Séries", "Série \(series.id) : \(info.episodes.count) épisodes" + (trailers["sr:\(series.id)"] != nil ? ", bande-annonce disponible" : ""))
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
              let data = try? await Net.data(url) else { return nil }
        let info = Xtream.vodInfo(data)
        if let tr = info.trailer { trailers[item.id] = tr; AppLog.i("Films", "« \(item.name) » : bande-annonce disponible") }
        guard let plot = info.plot else { return nil }
        plotCache[item.id] = plot
        return plot
    }

    /// youtube_trailer of a film ("mv:…") or a series ("sr:…"), once its details were read.
    func trailer(for id: String) -> String? { trailers[id] }

    /// Opens the trailer on YouTube (the app if installed, else the browser). Never uses the IPTV connection.
    func openTrailer(_ id: String, name: String) {
        guard let value = trailers[id], let url = Xtream.trailerURL(value) else { return }
        AppLog.i("Bande-annonce", "« \(name) » : ouverture de \(url.absoluteString)")
        UIApplication.shared.open(url, options: [:]) { ok in
            if !ok { AppLog.w("Bande-annonce", "YouTube n'a pas pu être ouvert") }
        }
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
        stopInline("lecture en plein écran d'une autre vidéo")
        let req = request(item, queue: queue)
        recordOpen(req.item)
        nowPlaying = req
    }

    /// A downloaded film or episode plays from the phone (no connection used); the next episode too if downloaded.
    private func request(_ item: MediaItem, queue: [MediaItem]) -> PlayRequest {
        let dm = DownloadManager.shared
        func local(_ m: MediaItem) -> MediaItem {
            guard m.kind != .live, !m.url.hasPrefix(DownloadManager.scheme), let d = dm.item(m.id), d.state == .done else { return m }
            return m.with(url: DownloadManager.scheme + m.id, ext: d.ext)
        }
        let it = local(item)
        if it.url != item.url { AppLog.i("Lecteur", "« \(item.name) » est téléchargé : lecture du fichier sur l'appareil") }
        return PlayRequest(item: it, queue: queue.map(local))
    }

    // MARK: inline player (v1.5)

    /// ▶ on a film or episode page: the video plays inside the page (`host` = the page), never by itself.
    /// The previous inline player is stopped first (one stream on the account).
    func playInline(_ item: MediaItem, queue: [MediaItem] = [], host: String) {
        stopInline("autre vidéo lancée")
        let req = request(item, queue: queue)
        recordOpen(req.item)
        let ctl = PlayerController(request: req, model: self, host: host)
        AppLog.i("Intégré", "Lecture dans la page (\(host)) : « \(req.item.name) »")
        inline = ctl
        ctl.begin()
    }

    /// Stops the inline player (page left, close button, another video, profile change).
    func stopInline(_ why: String) {
        guard let ctl = inline else { return }
        inline = nil
        AppLog.i("Intégré", "Lecture dans la page arrêtée (\(why))")
        if nowPlaying?.shared === ctl { nowPlaying = nil }
        ctl.end()
    }

    /// Double tap on the inline video (or its ⛶ button): the same controller goes full screen.
    func showFullscreen(_ ctl: PlayerController) {
        guard inline === ctl, nowPlaying == nil else { return }
        AppLog.i("Intégré", "Plein écran à \(TimeText.clock(ctl.position))" + (ctl.isPlaying ? "" : " (en pause)"))
        ctl.fullscreen = true
        nowPlaying = PlayRequest(item: ctl.item, queue: [], shared: ctl)
    }

    /// Closes the full-screen view of the inline player: the page shows the video again, at the same position.
    func leaveFullscreen() {
        guard let ctl = nowPlaying?.shared else { return }
        ctl.fullscreen = false
        nowPlaying = nil
    }

    /// Live channel opened (full screen or zapping): remembers the previous one for « Chaîne précédente ».
    func liveOpened(_ item: MediaItem) {
        guard item.kind == .live else { return }
        if let c = currentLive, c.id != item.id { previousLive = c }
        currentLive = item
    }

    // MARK: hidden and locked categories (v1.3)

    func catKey(_ sec: CatalogSection, _ id: String) -> String { "\(sec.rawValue):\(id)" }
    func catMode(_ sec: CatalogSection, _ id: String) -> Int { catModes[catKey(sec, id)] ?? 0 }

    func setCatMode(_ sec: CatalogSection, _ id: String, _ mode: Int, name: String) {
        let k = catKey(sec, id)
        if mode == 0 { catModes[k] = nil } else { catModes[k] = mode }
        Prefs.set("catModes-\(activeSource?.cacheKey ?? "")", catModes)
        AppLog.i("Catégories", "« \(name) » (\(self.name(sec))) : \(["visible", "masquée", "verrouillée"][min(max(mode, 0), 2)])")
    }

    /// Categories whose items are kept out of « Toutes », the search, « Récemment ajoutés »… (hidden, or locked
    /// and not opened with the PIN).
    func excludedCategories(_ sec: CatalogSection) -> Set<String> {
        let prefix = "\(sec.rawValue):"
        var out = Set<String>()
        for (k, m) in catModes where k.hasPrefix(prefix) && (m == 1 || (m == 2 && !categoriesUnlocked)) {
            out.insert(String(k.dropFirst(prefix.count)))
        }
        return out
    }

    func isLocked(_ sec: CatalogSection, _ id: String) -> Bool { catMode(sec, id) == 2 && !categoriesUnlocked }

    nonisolated static func isAdult(_ name: String) -> Bool {
        let f = Fold.fold(name)
        return f.contains("xxx") || f.contains("adult") || f.contains("+18") || f.contains("18+") || f.contains("porn")
    }

    nonisolated static func pinHash(_ pin: String) -> String { StableHash.hex("player-tv-pin|" + pin) }

    func checkPin(_ pin: String) -> Bool { Self.pinHash(pin) == Prefs.string("pinHash") }

    func setPin(_ pin: String) {
        Prefs.setString("pinHash", Self.pinHash(pin))
        hasPin = true
        AppLog.i("Catégories", "Code PIN enregistré")
    }

    /// Right PIN: every locked category opens until the app goes to the background.
    func unlockCategories(_ pin: String) -> Bool {
        guard checkPin(pin) else { AppLog.w("Catégories", "Code PIN incorrect"); return false }
        categoriesUnlocked = true
        AppLog.i("Catégories", "Catégories verrouillées ouvertes avec le code PIN")
        return true
    }

    // MARK: new episodes of favourite series (v1.3)

    /// Compares each favourite series' last_modified with the value kept: « Nouveau » when it changed.
    private func checkNewEpisodes(_ c: SeriesCatalog) {
        let key = activeSource?.cacheKey ?? ""
        var seen = Prefs.get("seriesSeen-\(key)", [String: Int64].self) ?? [:]
        var fresh = newSeries
        let byId = Dictionary(c.series.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for f in favorites where f.kind == .series {
            guard let sr = byId[f.seriesId] else { continue }
            if let old = seen[sr.id] {
                if sr.added > old && !fresh.contains(sr.id) {
                    fresh.insert(sr.id)
                    AppLog.i("Séries", "Nouveaux épisodes : « \(sr.name) » (modifiée le \(Date(timeIntervalSince1970: TimeInterval(sr.added))))")
                }
            } else {
                seen[sr.id] = sr.added
            }
        }
        Prefs.set("seriesSeen-\(key)", seen)
        if fresh != newSeries {
            newSeries = fresh
            Prefs.set("seriesNew-\(key)", Array(fresh))
        }
    }

    /// The series was opened: the badge goes.
    func markSeriesSeen(_ sr: Series) {
        let key = activeSource?.cacheKey ?? ""
        var seen = Prefs.get("seriesSeen-\(key)", [String: Int64].self) ?? [:]
        let current = findSeries(sr.id)?.added ?? sr.added
        if current > 0 { seen[sr.id] = current }
        Prefs.set("seriesSeen-\(key)", seen)
        if newSeries.contains(sr.id) {
            newSeries.remove(sr.id)
            Prefs.set("seriesNew-\(key)", Array(newSeries))
            AppLog.i("Séries", "Badge « Nouveau » retiré : « \(sr.name) » ouverte")
        }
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
            if f.kind == .series, let sr = findSeries(f.seriesId) { markSeriesSeen(sr) }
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
