import AVFoundation
import Foundation
import Network
import Photos
import UIKit

/// The screen stays on while something needs it (a video playing, a limited-speed download).
@MainActor
enum KeepAwake {
    private static var reasons = Set<String>()

    static func set(_ reason: String, _ on: Bool) {
        if on { reasons.insert(reason) } else { reasons.remove(reason) }
        UIApplication.shared.isIdleTimerDisabled = !reasons.isEmpty
    }
}

/// One film or episode to download (kept in Application Support/Downloads/downloads.json).
struct DownloadItem: Codable, Identifiable, Equatable {
    enum State: String, Codable { case queued, downloading, waiting, saving, done, failed }

    var id: String               // the media id ("mv:5001", "ep:800111"): same resume point as the stream
    var name: String
    var fileName: String         // « Titre.mp4 », « Série - S01E02 - Titre.mkv »
    var url: String
    var ext: String
    var kind: MediaKind
    var seriesId: String = ""
    var seriesName: String = ""
    var logo: String = ""
    var order: Int = 0           // position in the series (next episode offline)
    var total: Int64 = 0
    var received: Int64 = 0
    var state: State = .queued
    var reason: String = ""      // waiting / failed: playback, refused, wifi, offline, app, space, tries, gone, error
    var attempts: Int = 0
    var nextTry: Double = 0
    var added: Double = Date().timeIntervalSince1970
    var photoId: String?         // PHAsset local identifier (Photos, album Player TV)
    var inAlbum: Bool?           // false: saved with the « add only » access, outside the album
    var filePath: String?        // relative to Documents (Files > Player TV > Téléchargements)
    var note: String = ""
    var resumeBase: Int64 = 0    // background session: where the paused task's range started

    var fraction: Double { total > 0 ? min(max(Double(received) / Double(total), 0), 1) : 0 }
    var isActive: Bool { state == .queued || state == .downloading || state == .waiting || state == .saving }
}

/// The confirmation shown before a download starts: size, estimated time, free space.
struct DownloadAsk: Identifiable {
    let id = UUID()
    let entries: [DownloadItem]
    let total: Int64
    let unknown: Int
    let need: Int64
    let free: Int64?
    var enoughSpace: Bool { free.map { need <= $0 } ?? true }
}

/// Result of the audio rewrite of a downloaded mp4.
enum AudioRewrite {
    case rewritten(URL, String)
    case kept(String)
}

/// Downloads films and episodes, one at a time.
///
/// - Limited speed (1, 3 or 5 Mo/s): a foreground data task, read no faster than the limit (the task is suspended
///   when ahead, so the server slows down too). The app has to stay open: the screen is kept on.
/// - Unlimited: a background URLSession download task, which iOS carries on with the app closed.
/// - One connection on the account: while a network video plays, the download pauses; it resumes after with an
///   HTTP Range request. A refusal or a failure (any code) is retried every 5 min, 12 times at most.
/// - When done: .mp4 / .m4v / .mov go to Photos (album « Player TV »), keeping only the default audio language when
///   the file has several (AVFoundation export without re-encoding); other formats go to Documents/Téléchargements
///   (Files app).
@MainActor
final class DownloadManager: NSObject, ObservableObject {
    static let shared = DownloadManager()
    static let scheme = "ptvdl:"
    static let maxAttempts = 12
    static let photoExtensions: Set<String> = ["mp4", "m4v", "mov"]
    nonisolated static let backgroundId = "io.github.sapewm.playertv.downloads"

    @Published private(set) var items: [DownloadItem] = []
    /// 0 = unlimited, else Mo/s (1 000 000 bytes/s).
    @Published var speedLimit: Int {
        didSet {
            guard speedLimit != oldValue else { return }
            Prefs.setInt("dlSpeed", speedLimit)
            AppLog.i("Téléchargement", "Réglage : vitesse maximale \(Self.speedLog(speedLimit))")
            if current != nil { pauseCurrent("settings"); pump() }
        }
    }
    @Published var wifiOnly: Bool {
        didSet {
            guard wifiOnly != oldValue else { return }
            Prefs.setInt("dlWifiOnly", wifiOnly ? 1 : 0)
            AppLog.i("Téléchargement", "Réglage : Wi-Fi seulement \(wifiOnly ? "oui" : "non")")
            networkChanged(expensive: expensive, online: online)
        }
    }
    /// Measured speed of the running download (bytes / s).
    @Published private(set) var speed: Double = 0
    @Published var ask: DownloadAsk?
    @Published private(set) var checking = false
    @Published private(set) var foregroundRunning = false

    /// Default audio language of Réglages (set by AppModel).
    var audioLang = ""
    /// Screenshot runs (-PTDemoDownload go:…): the confirmation is accepted without a touch.
    var autoConfirm = false
    var backgroundCompletion: (() -> Void)?
    let retryDelay: TimeInterval

    private var current: String?
    private var generation = 0
    private var fetcher: ThrottledFetcher?
    private var bgTask: URLSessionDownloadTask?
    private var bgBase: Int64 = 0
    /// The background session failed without a reason (« unknown error »): the unlimited downloads of this run go
    /// through the foreground transfer, with no speed limit, instead.
    private var bgFallback = false
    /// The transfer of the current item goes through the foreground fetcher (limited speed, or the fallback above).
    var foregroundMode: Bool { speedLimit > 0 || bgFallback }
    private var transferStart = Date()
    private var transferStartBytes: Int64 = 0
    private var networkPlayback = 0
    private var blockedUntil: Double = 0
    private var expensive = false
    private var online = true
    private var ready = false
    private var lastSave = Date.distantPast
    private var ticker: Timer?
    private var backgroundTaskId: UIBackgroundTaskIdentifier = .invalid
    private let monitor = NWPathMonitor()
    private let bgDelegate = BackgroundDownloadDelegate()
    private lazy var bgSession: URLSession = {
        let c = URLSessionConfiguration.background(withIdentifier: Self.backgroundId)
        c.sessionSendsLaunchEvents = true
        c.isDiscretionary = false
        c.httpAdditionalHeaders = ["User-Agent": Net.userAgent]
        c.httpMaximumConnectionsPerHost = 1
        return URLSession(configuration: c, delegate: bgDelegate, delegateQueue: nil)
    }()

    private override init() {
        speedLimit = Prefs.int("dlSpeed", 1)
        wifiOnly = Prefs.int("dlWifiOnly", 1) == 1
        let d = UserDefaults.standard.double(forKey: "PTRetryDelay")
        retryDelay = d > 0 ? d : 300
        super.init()
        if UserDefaults.standard.bool(forKey: "PTReset") { try? FileManager.default.removeItem(at: Self.folder) }
        if let sp = UserDefaults.standard.string(forKey: "PTDlSpeed"), let v = Int(sp) { speedLimit = v }
        items = Self.load()
        for i in items.indices where items[i].state == .downloading { items[i].state = .queued }
        monitor.pathUpdateHandler = { path in
            MainActor.assumeIsolated {
                DownloadManager.shared.networkChanged(expensive: path.isExpensive, online: path.status == .satisfied)
            }
        }
        monitor.start(queue: .main)
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(appBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        nc.addObserver(self, selector: #selector(appForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
        bgSession.getAllTasks { tasks in
            DispatchQueue.main.async { MainActor.assumeIsolated { DownloadManager.shared.reattach(tasks) } }
        }
    }

    // MARK: files

    nonisolated static var folder: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    /// Documents/Téléchargements: shown in the Files app (On My iPhone > Player TV > Téléchargements).
    nonisolated static var filesFolder: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Téléchargements", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    nonisolated static func partURL(_ id: String) -> URL { folder.appendingPathComponent(safe(id) + ".part") }
    nonisolated static func resumeURL(_ id: String) -> URL { folder.appendingPathComponent(safe(id) + ".resume") }
    nonisolated static func stagedURL(_ d: DownloadItem) -> URL {
        let dir = folder.appendingPathComponent("prêts", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(d.fileName)
    }
    nonisolated static func fileSize(_ url: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }
    nonisolated static func freeSpace() -> Int64? {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        return (try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
    }

    private static var listURL: URL { folder.appendingPathComponent("downloads.json") }

    private static func load() -> [DownloadItem] {
        guard let data = try? Data(contentsOf: listURL) else { return [] }
        return (try? JSONDecoder().decode([DownloadItem].self, from: data)) ?? []
    }

    private func save(force: Bool = true) {
        if !force && Date().timeIntervalSince(lastSave) < 5 { return }
        lastSave = Date()
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: Self.listURL, options: .atomic) }
    }

    // MARK: names and small rules (also used by the tests)

    /// A file name without the characters iOS or the PC refuse.
    nonisolated static func safe(_ s: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:?%*|\"<>\n\r\t")
        let cleaned = s.components(separatedBy: bad).joined(separator: " ")
            .replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "video" : String(cleaned.prefix(120))
    }

    nonisolated static func movieFileName(_ name: String, ext: String) -> String {
        "\(safe(name)).\(ext.isEmpty ? "mp4" : ext.lowercased())"
    }

    nonisolated static func episodeFileName(series: String, season: Int, number: String, title: String, ext: String) -> String {
        let n = Int(number) ?? 0
        let code = String(format: "S%02dE%02d", season, n)
        let t = title.trimmingCharacters(in: .whitespaces)
        return safe(t.isEmpty ? "\(series) - \(code)" : "\(series) - \(code) - \(t)") + ".\(ext.isEmpty ? "mp4" : ext.lowercased())"
    }

    /// « bytes 0-99/1234 » -> 1234.
    nonisolated static func totalFromContentRange(_ header: String?) -> Int64? {
        guard let h = header, let slash = h.lastIndex(of: "/") else { return nil }
        return Int64(h[h.index(after: slash)...].trimmingCharacters(in: .whitespaces))
    }

    /// Seconds to download `bytes` at `limit` Mo/s (nil when unlimited or unknown size).
    nonisolated static func estimate(bytes: Int64, limit: Int) -> TimeInterval? {
        guard bytes > 0, limit > 0 else { return nil }
        return Double(bytes) / (Double(limit) * 1_000_000)
    }

    /// Room needed on the phone: the file, twice for an mp4 that may be rewritten with one audio language.
    nonisolated static func spaceNeeded(_ bytes: Int64, ext: String) -> Int64 {
        bytes * (photoExtensions.contains(ext.lowercased()) ? 2 : 1)
    }

    nonisolated static func speedLog(_ limit: Int) -> String { limit > 0 ? "\(limit) Mo/s" : "illimitée" }
    nonisolated static func mb(_ b: Int64) -> String { String(format: "%.1f Mo", Double(b) / 1_000_000) }

    /// The language codes a track may carry for a Réglages code (« fr » matches « fra », « fre », « fr-FR »).
    nonisolated static func languageMatches(code: String?, tag: String?, want: String) -> Bool {
        let w = want.lowercased()
        guard !w.isEmpty else { return false }
        let three: [String: [String]] = ["fr": ["fra", "fre"], "en": ["eng"], "ar": ["ara"], "es": ["spa"],
                                         "de": ["deu", "ger"], "it": ["ita"], "pt": ["por"], "tr": ["tur"]]
        let candidates = [code, tag].compactMap { $0?.lowercased() }
        for c in candidates {
            if c == w || c.hasPrefix(w + "-") || c.hasPrefix(w + "_") { return true }
            if (three[w] ?? []).contains(c) { return true }
        }
        return false
    }

    // MARK: asking, adding

    func item(_ id: String) -> DownloadItem? { items.first { $0.id == id } }
    private func index(_ id: String) -> Int? { items.firstIndex { $0.id == id } }
    func isDownloaded(_ id: String) -> Bool { item(id)?.state == .done }

    /// « Télécharger »: reads the sizes (HEAD), then shows the confirmation (size, estimated time, space).
    func request(_ entries: [DownloadItem]) {
        let fresh = entries.filter { e in !items.contains { $0.id == e.id && $0.state != .failed } }
        guard !fresh.isEmpty, !checking else { return }
        checking = true
        AppLog.i("Téléchargement", "Demande : \(fresh.count) élément(s), lecture des tailles")
        Task {
            var list = fresh
            for k in list.indices.prefix(40) {
                list[k].total = await Self.remoteSize(list[k].url) ?? 0
            }
            let total = list.reduce(Int64(0)) { $0 + $1.total }
            let need = list.reduce(Int64(0)) { $0 + Self.spaceNeeded($1.total, ext: $1.ext) } + 50_000_000
            let free = Self.freeSpace()
            checking = false
            let a = DownloadAsk(entries: list, total: total, unknown: list.filter { $0.total <= 0 }.count, need: need, free: free)
            if autoConfirm { autoConfirm = false; confirm(a) } else { ask = a }
            AppLog.i("Téléchargement", "Taille annoncée \(Self.mb(total)) (\(list.filter { $0.total <= 0 }.count) inconnue(s)), "
                     + "place libre \(free.map(Self.mb) ?? "inconnue"), place nécessaire \(Self.mb(need))")
        }
    }

    func confirm(_ a: DownloadAsk) {
        ask = nil
        guard a.enoughSpace else {
            AppLog.w("Téléchargement", "Refusé : pas assez de place (\(Self.mb(a.need)) nécessaires, \(Self.mb(a.free ?? 0)) libres)")
            return
        }
        for var e in a.entries {
            if let i = index(e.id) { items.remove(at: i) }
            e.state = .queued
            e.added = Date().timeIntervalSince1970
            items.append(e)
            AppLog.i("Téléchargement", "Ajouté à la file : « \(e.name) » → \(e.fileName) (\(e.total > 0 ? Self.mb(e.total) : "taille inconnue"))")
        }
        save()
        pump()
    }

    /// Size of a remote file: HEAD, else a one-byte Range request.
    nonisolated static func remoteSize(_ urlString: String) async -> Int64? {
        guard let url = URL(string: urlString) else { return nil }
        var head = URLRequest(url: url, timeoutInterval: 15)
        head.httpMethod = "HEAD"
        head.setValue(Net.userAgent, forHTTPHeaderField: "User-Agent")
        if let res = try? await URLSession.shared.data(for: head), let h = res.1 as? HTTPURLResponse,
           (200..<300).contains(h.statusCode), h.expectedContentLength > 0 {
            return h.expectedContentLength
        }
        var probe = URLRequest(url: url, timeoutInterval: 15)
        probe.setValue(Net.userAgent, forHTTPHeaderField: "User-Agent")
        probe.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        if let res = try? await URLSession.shared.data(for: probe), let h = res.1 as? HTTPURLResponse {
            if h.statusCode == 206, let t = totalFromContentRange(h.value(forHTTPHeaderField: "Content-Range")) { return t }
        }
        return nil
    }

    // MARK: the queue

    private func pump() {
        updateTicker()
        guard ready, current == nil else { return }
        let now = Date().timeIntervalSince1970
        if now < blockedUntil { return }
        guard let i = items.firstIndex(where: { $0.state == .queued || ($0.state == .waiting && $0.nextTry <= now) }) else { return }
        if networkPlayback > 0 { setWaiting(i, "playback"); return }
        if !online { setWaiting(i, "offline"); return }
        if wifiOnly && expensive { setWaiting(i, "wifi"); return }
        if foregroundMode && UIApplication.shared.applicationState == .background { setWaiting(i, "app"); return }
        start(i)
    }

    private func setWaiting(_ i: Int, _ reason: String) {
        guard items[i].state != .waiting || items[i].reason != reason else { return }
        items[i].state = .waiting
        items[i].reason = reason
        items[i].nextTry = 0
        AppLog.i("Téléchargement", "« \(items[i].name) » en attente : \(Self.reasonLog(reason))")
        save()
    }

    nonisolated static func reasonLog(_ r: String) -> String {
        switch r {
        case "playback": return "lecture en cours (une seule connexion sur le compte)"
        case "refused": return "refus ou échec du serveur"
        case "wifi": return "pas de Wi-Fi (réglage « Wi-Fi seulement »)"
        case "offline": return "pas de réseau"
        case "app": return "appli en arrière-plan (vitesse limitée : l'appli doit rester ouverte)"
        case "settings": return "réglage changé"
        default: return r
        }
    }

    private func start(_ i: Int) {
        var d = items[i]
        guard let url = URL(string: d.url) else { fail(i, "error", "adresse invalide : \(d.url)"); return }
        let part = Self.partURL(d.id)
        var offset = Self.fileSize(part)
        if d.total > 0, offset > d.total { try? FileManager.default.removeItem(at: part); offset = 0 }
        if d.total > 0, let free = Self.freeSpace() {
            let need = Self.spaceNeeded(d.total - offset, ext: d.ext)
            if need > free {
                fail(i, "space", "pas assez de place : \(Self.mb(need)) nécessaires, \(Self.mb(free)) libres")
                pump()
                return
            }
        }
        generation += 1
        let gen = generation
        d.received = offset
        d.state = .downloading
        d.reason = ""
        items[i] = d
        current = d.id
        transferStart = Date()
        transferStartBytes = offset
        speed = 0
        AppLog.i("Téléchargement", "Début : « \(d.name) » — \(d.url) — taille \(d.total > 0 ? Self.mb(d.total) : "inconnue"), "
                 + "vitesse max \(Self.speedLog(speedLimit))" + (offset > 0 ? ", reprise à \(Self.mb(offset)) (HTTP Range)" : "")
                 + ", essai \(d.attempts + 1)" + (foregroundMode ? " (appli ouverte, écran allumé)" : " (session d'arrière-plan d'iOS)"))
        // Paused just after the last byte: the file is whole, a request « bytes=total- » would get a 416.
        if d.total > 0 && offset >= d.total {
            AppLog.i("Téléchargement", "« \(d.name) » déjà reçu en entier (\(Self.mb(offset))) : rien à demander au serveur")
            finished(gen, error: nil, gotBytes: true)
            return
        }
        if foregroundMode {
            try? FileManager.default.removeItem(at: Self.resumeURL(d.id))
            // 0 (fallback of the unlimited speed): 1 Go/s, i.e. no real limit.
            let rate = speedLimit > 0 ? Double(speedLimit) * 1_000_000 : 1_000_000_000
            let f = ThrottledFetcher(url: url, offset: offset, part: part, rate: rate, allowExpensive: !wifiOnly)
            f.onResponse = { status, total, range in
                DispatchQueue.main.async { MainActor.assumeIsolated { DownloadManager.shared.gotResponse(gen, status, total, range) } }
            }
            f.onProgress = { received in
                DispatchQueue.main.async { MainActor.assumeIsolated { DownloadManager.shared.progress(gen, received, expected: 0) } }
            }
            f.onFinish = { error, gotBytes in
                DispatchQueue.main.async { MainActor.assumeIsolated { DownloadManager.shared.finished(gen, error: error, gotBytes: gotBytes) } }
            }
            fetcher = f
            foregroundRunning = true
            KeepAwake.set("téléchargement", true)
            f.start()
        } else {
            let task: URLSessionDownloadTask
            let rd = try? Data(contentsOf: Self.resumeURL(d.id))
            try? FileManager.default.removeItem(at: Self.resumeURL(d.id))
            if let rd, d.resumeBase == offset {
                task = bgSession.downloadTask(withResumeData: rd)
                bgBase = d.resumeBase
                AppLog.i("Téléchargement", "Reprise de la session d'arrière-plan (données de reprise d'iOS)")
            } else {
                var req = URLRequest(url: url)
                req.setValue(Net.userAgent, forHTTPHeaderField: "User-Agent")
                if offset > 0 { req.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range") }
                req.allowsExpensiveNetworkAccess = !wifiOnly
                req.allowsConstrainedNetworkAccess = !wifiOnly
                task = bgSession.downloadTask(with: req)
                bgBase = offset
            }
            task.taskDescription = "\(d.id)|\(bgBase)|\(gen)"
            if d.total > 0 { task.countOfBytesClientExpectsToReceive = d.total - bgBase }
            bgTask = task
            foregroundRunning = false
            task.resume()
        }
        save()
    }

    /// Server answer of the limited-speed transfer.
    private func gotResponse(_ gen: Int, _ status: Int, _ total: Int64, _ range: Bool) {
        guard gen == generation, let id = current, let i = index(id) else { return }
        if (200..<300).contains(status) {
            if total > 0 { items[i].total = total }
            AppLog.i("Téléchargement", "Réponse du serveur : HTTP \(status)" + (range ? " (reprise acceptée)" : "")
                     + (total > 0 ? ", taille \(Self.mb(total))" : ""))
        }
    }

    private func progress(_ gen: Int, _ received: Int64, expected: Int64) {
        guard gen == generation, let id = current, let i = index(id) else { return }
        items[i].received = received
        if expected > 0 && items[i].total <= 0 { items[i].total = expected }
        if received > transferStartBytes, items[i].attempts > 0 { items[i].attempts = 0 }
        let secs = Date().timeIntervalSince(transferStart)
        if secs > 0.5 { speed = Double(received - transferStartBytes) / secs }
        save(force: false)
    }

    private func finished(_ gen: Int, error: String?, gotBytes: Bool) {
        guard gen == generation, let id = current, let i = index(id) else { return }
        endTransfer()
        let d = items[i]
        let got = d.received - transferStartBytes
        let secs = max(Date().timeIntervalSince(transferStart), 0.001)
        let measured = String(format: "%.2f Mo/s", Double(got) / secs / 1_000_000)
        if let error {
            AppLog.w("Téléchargement", "Arrêt de « \(d.name) » à \(Self.mb(d.received)) : \(error) (\(Self.mb(got)) reçus en \(Int(secs)) s, vitesse mesurée \(measured))")
            retryLater(i, gotBytes: gotBytes || got > 0)
            return
        }
        if d.total > 0 && d.received < d.total {
            AppLog.w("Téléchargement", "Transfert incomplet (\(Self.mb(d.received)) / \(Self.mb(d.total))) : reprise plus tard")
            retryLater(i, gotBytes: got > 0)
            return
        }
        AppLog.i("Téléchargement", "Transfert terminé : « \(d.name) », \(Self.mb(d.received)) ; ce passage : \(Self.mb(got)) en \(String(format: "%.1f", secs)) s, vitesse mesurée \(measured)")
        items[i].state = .saving
        items[i].reason = ""
        save()
        Task { await finalize(id) }
        pump()
    }

    private func retryLater(_ i: Int, gotBytes: Bool) {
        items[i].attempts = gotBytes ? 1 : items[i].attempts + 1
        if items[i].attempts >= Self.maxAttempts {
            fail(i, "tries", "\(Self.maxAttempts) essais sans succès : abandon (bouton « Réessayer » dans Téléchargés)")
        } else {
            let next = Date().timeIntervalSince1970 + retryDelay
            items[i].state = .waiting
            items[i].reason = "refused"
            items[i].nextTry = next
            blockedUntil = next
            AppLog.i("Téléchargement", "Nouvel essai dans \(Int(retryDelay)) s (essai \(items[i].attempts + 1)/\(Self.maxAttempts)), ou dès la fin de la lecture")
        }
        save()
        updateTicker()
    }

    private func fail(_ i: Int, _ reason: String, _ text: String) {
        items[i].state = .failed
        items[i].reason = reason
        AppLog.e("Téléchargement", "Échec de « \(items[i].name) » : \(text)")
        save()
    }

    private func endTransfer() {
        current = nil
        fetcher = nil
        bgTask = nil
        speed = 0
        if foregroundRunning { foregroundRunning = false }
        KeepAwake.set("téléchargement", false)
        endBackgroundTime()
    }

    /// Stops the running transfer and keeps what was received (resumed later with Range).
    private func pauseCurrent(_ reason: String) {
        guard let id = current, let i = index(id) else { return }
        generation += 1
        let got = items[i].received - transferStartBytes
        let secs = max(Date().timeIntervalSince(transferStart), 0.001)
        if let f = fetcher { f.stop() }
        if let t = bgTask {
            let base = bgBase
            t.cancel(byProducingResumeData: { data in
                DispatchQueue.main.async { MainActor.assumeIsolated { DownloadManager.shared.keepResumeData(id, data, base: base) } }
            })
        }
        endTransfer()
        items[i].state = .waiting
        items[i].reason = reason
        items[i].nextTry = 0
        AppLog.i("Téléchargement", "Pause de « \(items[i].name) » à \(Self.mb(items[i].received)) : \(Self.reasonLog(reason)) "
                 + String(format: "(vitesse mesurée %.2f Mo/s)", Double(got) / secs / 1_000_000))
        save()
    }

    private func keepResumeData(_ id: String, _ data: Data?, base: Int64) {
        guard let i = index(id) else { return }
        if let data {
            try? data.write(to: Self.resumeURL(id))
            items[i].resumeBase = base
            AppLog.i("Téléchargement", "Données de reprise d'iOS gardées (\(data.count) octets)")
        } else {
            AppLog.w("Téléchargement", "iOS n'a pas donné de données de reprise : reprise à \(Self.mb(Self.fileSize(Self.partURL(id)))) par HTTP Range")
        }
        save()
    }

    private func reattach(_ tasks: [URLSessionTask]) {
        for t in tasks {
            guard let tag = Self.parseTag(t.taskDescription), let dt = t as? URLSessionDownloadTask,
                  let i = index(tag.id), current == nil, items[i].state != .done else { t.cancel(); continue }
            generation += 1
            dt.taskDescription = "\(tag.id)|\(tag.base)|\(generation)"
            current = tag.id
            bgTask = dt
            bgBase = tag.base
            transferStart = Date()
            transferStartBytes = items[i].received
            items[i].state = .downloading
            dt.resume()
            AppLog.i("Téléchargement", "« \(items[i].name) » continue dans la session d'arrière-plan d'iOS")
        }
        ready = true
        for d in items where d.state == .saving { Task { await finalize(d.id) } }
        pump()
    }

    nonisolated static func parseTag(_ s: String?) -> (id: String, base: Int64, gen: Int)? {
        guard let parts = s?.split(separator: "|", omittingEmptySubsequences: false), parts.count >= 2 else { return nil }
        return (String(parts[0]), Int64(parts[1]) ?? 0, parts.count > 2 ? Int(parts[2]) ?? 0 : 0)
    }

    // MARK: background session events (from BackgroundDownloadDelegate, on the main queue)

    func bgProgress(_ tag: String?, received: Int64, expected: Int64) {
        guard let t = Self.parseTag(tag), t.gen == generation else { return }
        progress(t.gen, t.base + received, expected: expected > 0 ? t.base + expected : 0)
    }

    func bgFinished(_ tag: String?, status: Int, error: String?) {
        guard let t = Self.parseTag(tag) else { return }
        if current == t.id, let i = index(t.id), error == nil {
            items[i].received = Self.fileSize(Self.partURL(t.id))
            if items[i].total <= 0 { items[i].total = items[i].received }
        }
        if current == t.id {
            finished(generation, error: error, gotBytes: false)
        } else if error == nil, let i = index(t.id), items[i].state != .done {
            items[i].state = .saving
            save()
            Task { await finalize(t.id) }
        }
    }

    func bgFailed(_ tag: String?, error: String, resumeData: Data?, unknown: Bool = false) {
        guard let t = Self.parseTag(tag), current == t.id, t.gen == generation else { return }
        if let resumeData { keepResumeData(t.id, resumeData, base: t.base) }
        if unknown && resumeData == nil && !bgFallback, let i = index(t.id) {
            bgFallback = true
            AppLog.w("Téléchargement", "La session d'arrière-plan d'iOS a échoué (\(error)) : le téléchargement continue "
                     + "au premier plan, sans limite de vitesse (appli ouverte) jusqu'au prochain lancement")
            generation += 1
            endTransfer()
            start(i)
            return
        }
        finished(generation, error: error, gotBytes: resumeData != nil)
    }

    // MARK: playback, network, app life

    /// A network video starts (preview or full screen): one connection on the account, the download waits.
    func playbackStarted() {
        networkPlayback += 1
        if networkPlayback == 1 && current != nil { pauseCurrent("playback") }
    }

    func playbackEnded() {
        networkPlayback = max(networkPlayback - 1, 0)
        guard networkPlayback == 0 else { return }
        blockedUntil = 0
        var any = false
        for i in items.indices where items[i].state == .waiting {
            items[i].nextTry = 0
            any = true
        }
        if any { AppLog.i("Téléchargement", "Lecture arrêtée : reprise des téléchargements") }
        pump()
    }

    private func networkChanged(expensive exp: Bool, online on: Bool) {
        expensive = exp
        online = on
        if current != nil {
            if !on { pauseCurrent("offline") } else if wifiOnly && exp { pauseCurrent("wifi") }
        }
        pump()
    }

    @objc private func appBackground() {
        guard current != nil, fetcher != nil else { return }
        AppLog.i("Téléchargement", "Appli en arrière-plan pendant un téléchargement à vitesse limitée : il continue quelques secondes, puis attend le retour de l'appli")
        backgroundTaskId = UIApplication.shared.beginBackgroundTask(withName: "téléchargement") {
            MainActor.assumeIsolated {
                DownloadManager.shared.pauseCurrent("app")
                DownloadManager.shared.endBackgroundTime()
            }
        }
    }

    @objc private func appForeground() { pump() }

    private func endBackgroundTime() {
        if backgroundTaskId != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTaskId)
            backgroundTaskId = .invalid
        }
    }

    private func updateTicker() {
        let needed = items.contains { $0.state == .queued || $0.state == .waiting }
        if needed && ticker == nil {
            ticker = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
                MainActor.assumeIsolated { DownloadManager.shared.pump() }
            }
        } else if !needed, let t = ticker {
            t.invalidate()
            ticker = nil
        }
    }

    // MARK: user actions

    func retry(_ id: String) {
        guard let i = index(id) else { return }
        items[i].attempts = 0
        items[i].state = .queued
        items[i].reason = ""
        items[i].nextTry = 0
        blockedUntil = 0
        AppLog.i("Téléchargement", "Réessayer : « \(items[i].name) »")
        save()
        pump()
    }

    /// Cancel (while downloading) or delete (when done): the file leaves the phone too.
    func remove(_ id: String) {
        guard let i = index(id) else { return }
        let d = items[i]
        if current == id {
            generation += 1
            fetcher?.stop()
            bgTask?.cancel()
            endTransfer()
        }
        let fm = FileManager.default
        try? fm.removeItem(at: Self.partURL(id))
        try? fm.removeItem(at: Self.resumeURL(id))
        try? fm.removeItem(at: Self.stagedURL(d))
        if let pid = d.photoId {
            Task {
                let ok = await Self.deleteFromPhotos(pid)
                if ok {
                    self.drop(id)
                    AppLog.i("Téléchargement", "Supprimé : « \(d.name) » (effacé de Photos)")
                } else {
                    AppLog.w("Téléchargement", "Photos n'a pas effacé « \(d.name) » (refusé ou impossible) : il reste dans la liste")
                }
            }
            return
        }
        if let fp = d.filePath {
            let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(fp)
            try? fm.removeItem(at: url)
        }
        drop(id)
        AppLog.i("Téléchargement", d.state == .done ? "Supprimé : « \(d.name) » (fichier effacé de l'appareil)" : "Annulé : « \(d.name) »")
        pump()
    }

    private func drop(_ id: String) {
        items.removeAll { $0.id == id }
        save()
    }

    // MARK: finishing: audio language, Photos or Files

    private func finalize(_ id: String) async {
        guard let d0 = item(id) else { return }
        let fm = FileManager.default
        let part = Self.partURL(id)
        let staged = Self.stagedURL(d0)
        if fm.fileExists(atPath: part.path) {
            try? fm.removeItem(at: staged)
            do { try fm.moveItem(at: part, to: staged) } catch {
                if let i = index(id) { fail(i, "error", "fichier non déplaçable (\(AppLog.describe(error)))") }
                return
            }
        }
        guard fm.fileExists(atPath: staged.path) else {
            if let i = index(id) { fail(i, "gone", "fichier téléchargé introuvable") }
            return
        }
        let file = staged
        let ext = d0.ext.lowercased()
        var note = ""
        if Self.photoExtensions.contains(ext) {
            let before = Self.fileSize(file)
            switch await Self.keepOneAudio(file, lang: audioLang) {
            case .rewritten(let out, let kept):
                let after = Self.fileSize(out)
                try? fm.removeItem(at: file)
                try? fm.moveItem(at: out, to: file)
                note = kept
                AppLog.i("Téléchargement", "Réécrit sans réencodage : langue audio gardée « \(kept) », taille \(Self.mb(before)) → \(Self.mb(after))")
            case .kept(let why):
                AppLog.i("Téléchargement", "Fichier gardé entier (\(why))")
            }
            if let pid = await Self.saveToPhotos(file, name: d0.fileName) {
                guard let i = index(id) else { return }
                items[i].photoId = pid
                let rw = PHPhotoLibrary.authorizationStatus(for: .readWrite)
                let album = rw == .authorized || rw == .limited
                items[i].inAlbum = album
                items[i].state = .done
                items[i].note = note
                items[i].received = max(items[i].received, Self.fileSize(file))
                save()
                try? fm.removeItem(at: file)
                AppLog.i("Téléchargement", "Enregistré dans Photos" + (album ? ", album « Player TV »" : " (hors album)") + " : « \(d0.fileName) »")
                return
            }
            AppLog.w("Téléchargement", "Photos indisponible (autorisation refusée ou format refusé) : le fichier va dans Fichiers")
        }
        let dest = Self.uniqueURL(Self.filesFolder, d0.fileName)
        do { try fm.moveItem(at: file, to: dest) } catch {
            if let i = index(id) { fail(i, "error", "enregistrement impossible (\(AppLog.describe(error)))") }
            return
        }
        guard let i = index(id) else { try? fm.removeItem(at: dest); return }
        items[i].filePath = "Téléchargements/" + dest.lastPathComponent
        items[i].state = .done
        items[i].note = note
        save()
        AppLog.i("Téléchargement", "Enregistré dans Fichiers > Sur mon iPhone > Player TV > Téléchargements : « \(dest.lastPathComponent) » (\(Self.mb(Self.fileSize(dest))))")
    }

    nonisolated static func uniqueURL(_ dir: URL, _ name: String) -> URL {
        var url = dir.appendingPathComponent(name)
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent("\(base) (\(n)).\(ext)")
            n += 1
        }
        return url
    }

    /// Keeps only the audio track in `lang` (export without re-encoding), when the mp4 has several languages.
    nonisolated static func keepOneAudio(_ src: URL, lang: String) async -> AudioRewrite {
        guard !lang.isEmpty else { return .kept("langue audio par défaut des Réglages : Auto") }
        let asset = AVURLAsset(url: src)
        guard let audio = try? await asset.loadTracks(withMediaType: .audio) else { return .kept("pistes audio illisibles") }
        guard audio.count > 1 else { return .kept("\(audio.count) piste audio") }
        var chosen: AVAssetTrack?
        var codes: [String] = []
        for t in audio {
            let code = (try? await t.load(.languageCode)) ?? nil
            let tag = (try? await t.load(.extendedLanguageTag)) ?? nil
            codes.append(code ?? tag ?? "?")
            if chosen == nil, languageMatches(code: code, tag: tag, want: lang) { chosen = t }
        }
        guard let keep = chosen else { return .kept("aucune piste « \(lang) » parmi \(codes.joined(separator: ", "))") }
        do {
            let comp = AVMutableComposition()
            let duration = try await asset.load(.duration)
            let range = CMTimeRange(start: .zero, duration: duration)
            for v in try await asset.loadTracks(withMediaType: .video) {
                let ct = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
                try ct?.insertTimeRange(range, of: v, at: .zero)
                ct?.preferredTransform = try await v.load(.preferredTransform)
            }
            let at = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            try at?.insertTimeRange(range, of: keep, at: .zero)
            at?.languageCode = try await keep.load(.languageCode)
            at?.extendedLanguageTag = try await keep.load(.extendedLanguageTag)
            guard let ex = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetPassthrough) else {
                return .kept("export sans réencodage indisponible")
            }
            let out = src.deletingLastPathComponent().appendingPathComponent("export-\(UUID().uuidString).mp4")
            ex.outputURL = out
            ex.outputFileType = .mp4
            ex.shouldOptimizeForNetworkUse = true
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                ex.exportAsynchronously { c.resume() }
            }
            guard ex.status == .completed else {
                try? FileManager.default.removeItem(at: out)
                return .kept("export refusé (\(ex.error.map(AppLog.describe) ?? "état \(ex.status.rawValue)"))")
            }
            return .rewritten(out, "\(lang) (\(codes.count) langues au départ : \(codes.joined(separator: ", ")))")
        } catch {
            return .kept("composition impossible (\(AppLog.describe(error)))")
        }
    }

    // MARK: Photos

    private final class IdBox: @unchecked Sendable { var id: String? }

    nonisolated static func photosAllowed() async -> Bool {
        let now = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if now == .authorized || now == .limited { return true }
        guard now == .notDetermined else { return false }
        let s = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        AppLog.i("Téléchargement", "Autorisation Photos : \(s == .authorized ? "accordée" : (s == .limited ? "limitée" : "refusée"))")
        return s == .authorized || s == .limited
    }

    /// Saving: the full access (album « Player TV », deletion from the app), or the « add only » access the user
    /// may have kept (the video then goes to Photos without the album). Asks for the full access the first time.
    nonisolated static func photosSaveAccess() async -> (allowed: Bool, full: Bool) {
        let rw = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if rw == .authorized || rw == .limited { return (true, true) }
        if PHPhotoLibrary.authorizationStatus(for: .addOnly) == .authorized { return (true, false) }
        guard rw == .notDetermined else { return (false, false) }
        let full = await photosAllowed()
        return (full, full)
    }

    nonisolated static func saveToPhotos(_ file: URL, name: String) async -> String? {
        let access = await photosSaveAccess()
        guard access.allowed else { return nil }
        if !access.full {
            AppLog.i("Téléchargement", "Photos en « ajout seul » : vidéo ajoutée sans l'album « Player TV » (la supprimer depuis l'appli demandera l'accès complet)")
        }
        let opts = PHFetchOptions()
        opts.predicate = NSPredicate(format: "title = %@", "Player TV")
        let album = access.full
            ? PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: opts).firstObject : nil
        let full = access.full
        let box = IdBox()
        let ok: Bool = await withCheckedContinuation { c in
            PHPhotoLibrary.shared().performChanges({
                let req = PHAssetCreationRequest.forAsset()
                let o = PHAssetResourceCreationOptions()
                o.shouldMoveFile = true
                o.originalFilename = name
                req.addResource(with: .video, fileURL: file, options: o)
                guard let ph = req.placeholderForCreatedAsset else { return }
                box.id = ph.localIdentifier
                guard full else { return }
                if let album, let change = PHAssetCollectionChangeRequest(for: album) {
                    change.addAssets([ph] as NSArray)
                } else {
                    PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: "Player TV").addAssets([ph] as NSArray)
                }
            }, completionHandler: { success, error in
                if let error { AppLog.w("Téléchargement", "Photos : \(AppLog.describe(error))") }
                c.resume(returning: success)
            })
        }
        return ok ? box.id : nil
    }

    /// iOS always asks the user to confirm. true when gone (or already gone from Photos).
    nonisolated static func deleteFromPhotos(_ localId: String) async -> Bool {
        guard await photosAllowed() else { return false }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: [localId], options: nil)
        guard assets.count > 0 else { return true }
        return await withCheckedContinuation { c in
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.deleteAssets(assets)
            }, completionHandler: { success, _ in c.resume(returning: success) })
        }
    }

    // MARK: offline playback

    /// The file to play for a finished download (a Photos video is read through its asset).
    func playableURL(_ id: String) async -> URL? {
        guard let d = item(id), d.state == .done else { return nil }
        if let fp = d.filePath {
            let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(fp)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        guard let pid = d.photoId, await Self.photosAllowed() else { return nil }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [pid], options: nil).firstObject else { return nil }
        return await withCheckedContinuation { c in
            let o = PHVideoRequestOptions()
            o.isNetworkAccessAllowed = false
            o.deliveryMode = .highQualityFormat
            o.version = .original
            PHImageManager.default().requestAVAsset(forVideo: asset, options: o) { av, _, _ in
                c.resume(returning: (av as? AVURLAsset)?.url)
            }
        }
    }

    /// A finished download as something the player opens (url « ptvdl:<id> »).
    func mediaItem(_ d: DownloadItem) -> MediaItem {
        MediaItem(id: d.id, name: d.name, url: Self.scheme + d.id, logo: d.logo, categoryName: d.seriesName,
                  kind: d.kind, seriesId: d.seriesId, ext: d.ext)
    }

    /// The downloaded episodes of a series, in order (next episode offline).
    func downloadedEpisodes(_ seriesId: String) -> [MediaItem] {
        items.filter { $0.state == .done && $0.kind == .episode && $0.seriesId == seriesId && !seriesId.isEmpty }
            .sorted { $0.order < $1.order }
            .map(mediaItem)
    }
}

/// Background session callbacks (any queue): files are moved at once, the state goes to the main queue.
final class BackgroundDownloadDelegate: NSObject, URLSessionDownloadDelegate {
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let tag = downloadTask.taskDescription
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        var problem: String?
        if let t = DownloadManager.parseTag(tag), (200..<300).contains(status) {
            do {
                try Self.merge(location, into: DownloadManager.partURL(t.id), base: t.base, partial: status == 206)
            } catch {
                problem = "fichier non enregistré (\(AppLog.describe(error)))"
            }
        } else {
            problem = "HTTP \(status)"
        }
        let result = problem
        DispatchQueue.main.async {
            MainActor.assumeIsolated { DownloadManager.shared.bgFinished(tag, status: status, error: result) }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let tag = downloadTask.taskDescription
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                DownloadManager.shared.bgProgress(tag, received: totalBytesWritten, expected: totalBytesExpectedToWrite)
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }   // our pause or cancel
        let tag = task.taskDescription
        let resume = ns.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        let text = AppLog.describe(error)
        let unknown = ns.domain == NSURLErrorDomain && ns.code == NSURLErrorUnknown
        DispatchQueue.main.async {
            MainActor.assumeIsolated { DownloadManager.shared.bgFailed(tag, error: text, resumeData: resume, unknown: unknown) }
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                DownloadManager.shared.backgroundCompletion?()
                DownloadManager.shared.backgroundCompletion = nil
            }
        }
    }

    /// 200: the file is the whole video. 206: it is the rest after `base` bytes, appended to the part file.
    static func merge(_ tmp: URL, into part: URL, base: Int64, partial: Bool) throws {
        let fm = FileManager.default
        if !partial || base == 0 || !fm.fileExists(atPath: part.path) {
            try? fm.removeItem(at: part)
            try fm.moveItem(at: tmp, to: part)
            return
        }
        let out = try FileHandle(forWritingTo: part)
        defer { try? out.close() }
        try out.truncate(atOffset: UInt64(base))
        try out.seekToEnd()
        let input = try FileHandle(forReadingFrom: tmp)
        defer { try? input.close() }
        while let chunk = try input.read(upToCount: 4 << 20), !chunk.isEmpty {
            try out.write(contentsOf: chunk)
        }
        try? fm.removeItem(at: tmp)
    }
}

/// A foreground transfer at no more than `rate` bytes / s, appended to a part file.
/// The file is asked in pieces of about 2 s (HTTP Range « bytes=a-b »), one after the other on the same
/// connection, with a pause between them: the server itself never sends faster than the limit (a single
/// request read slowly does not work: iOS reads the whole answer into memory as fast as the network allows).
/// A server that ignores Range sends the whole file in one answer: it is then read with pauses (best effort).
/// Every callback runs on its own serial queue.
final class ThrottledFetcher: NSObject, URLSessionDataDelegate {
    var onResponse: ((Int, Int64, Bool) -> Void)?
    var onProgress: ((Int64) -> Void)?
    var onFinish: ((String?, Bool) -> Void)?

    private let url: URL
    private var offset: Int64
    private let part: URL
    private let rate: Double
    private let allowExpensive: Bool
    private let queue = DispatchQueue(label: "playertv.download")
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var handle: FileHandle?
    private var received: Int64 = 0
    private var total: Int64 = 0
    private var chunkStart = Date()
    private var chunkFrom: Int64 = 0
    private var chunkAsked: Int64 = 0
    private var responded = false
    private var continuous = false      // Range ignored: the whole file in one answer
    private var windowStart = Date()
    private var windowBytes: Int64 = 0
    private var lastReport = Date.distantPast
    private var stopped = false
    private var finished = false
    private var failStatus: Int?
    private var writeError: String?
    private var gotBytes = false

    /// Bytes asked per request: about 2 s at the limit (at least 256 Ko).
    var chunkSize: Int64 { Int64(max(rate * 2, 262_144)) }

    init(url: URL, offset: Int64, part: URL, rate: Double, allowExpensive: Bool) {
        self.url = url
        self.offset = offset
        self.part = part
        self.rate = rate
        self.allowExpensive = allowExpensive
        super.init()
    }

    func start() {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 30
        c.timeoutIntervalForResource = 7 * 24 * 3600
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil
        c.httpMaximumConnectionsPerHost = 1
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        q.underlyingQueue = queue
        session = URLSession(configuration: c, delegate: self, delegateQueue: q)
        queue.async {
            self.received = self.offset
            let fm = FileManager.default
            if !fm.fileExists(atPath: self.part.path) { fm.createFile(atPath: self.part.path, contents: nil) }
            do {
                let h = try FileHandle(forWritingTo: self.part)
                try h.truncate(atOffset: UInt64(self.offset))
                try h.seekToEnd()
                self.handle = h
            } catch {
                self.writeError = "fichier inaccessible (\(AppLog.describe(error)))"
                self.finish()
                return
            }
            self.requestNext()
        }
    }

    /// Stops for good (pause or cancel): no more callbacks.
    func stop() {
        queue.async {
            self.stopped = true
            self.task?.cancel()
            self.session?.invalidateAndCancel()
            try? self.handle?.close()
            self.handle = nil
        }
    }

    private func requestNext() {
        guard !stopped, let session else { return }
        var req = URLRequest(url: url)
        req.setValue(Net.userAgent, forHTTPHeaderField: "User-Agent")
        chunkFrom = received
        chunkAsked = chunkSize
        if total > 0 { chunkAsked = min(chunkAsked, total - received) }
        req.setValue("bytes=\(received)-\(received + chunkAsked - 1)", forHTTPHeaderField: "Range")
        req.allowsExpensiveNetworkAccess = allowExpensive
        req.allowsConstrainedNetworkAccess = allowExpensive
        chunkStart = Date()
        let t = session.dataTask(with: req)
        task = t
        t.resume()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        guard (200..<300).contains(status), !stopped else {
            failStatus = status
            completionHandler(.cancel)
            return
        }
        if status == 200 {
            // The server ignored Range: the whole file comes in this answer, from the start.
            continuous = true
            if received > 0 {
                received = 0
                offset = 0
                do { try handle?.truncate(atOffset: 0) } catch {}
            }
            total = response.expectedContentLength > 0 ? response.expectedContentLength : 0
            windowStart = Date()
            windowBytes = 0
        } else if total <= 0 {
            total = DownloadManager.totalFromContentRange(http?.value(forHTTPHeaderField: "Content-Range")) ?? 0
        }
        if !responded {
            responded = true
            onResponse?(status, total, status == 206 && offset > 0)
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !stopped, let h = handle else { return }
        do {
            try h.write(contentsOf: data)
        } catch {
            writeError = "écriture impossible (\(AppLog.describe(error)))"
            dataTask.cancel()
            return
        }
        gotBytes = true
        received += Int64(data.count)
        let now = Date()
        if now.timeIntervalSince(lastReport) >= 0.5 {
            lastReport = now
            onProgress?(received)
        }
        guard continuous else { return }
        // Range ignored: the reading is slowed down here (the server may still send faster, iOS buffering it).
        windowBytes += Int64(data.count)
        let due = Double(windowBytes) / rate
        let elapsed = now.timeIntervalSince(windowStart)
        if due - elapsed > 0.02 { Thread.sleep(forTimeInterval: min(due - elapsed, 2)) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard !stopped else { return }
        if failStatus == 416, total > 0, received >= total {
            failStatus = nil   // asked past the end: everything is there
        } else if failStatus != nil || writeError != nil || error != nil {
            finish(error)
            return
        }
        let gotThisChunk = received - chunkFrom
        let more = !continuous && (total > 0 ? received < total : gotThisChunk >= chunkAsked)
        if more && gotThisChunk > 0 {
            // Next piece once the time this one is worth at the limit has passed.
            let wait = Double(gotThisChunk) / rate - Date().timeIntervalSince(chunkStart)
            queue.asyncAfter(deadline: .now() + max(wait, 0)) { [weak self] in self?.requestNext() }
            return
        }
        finish(nil)
    }

    private func finish(_ error: Error? = nil) {
        guard !finished else { return }
        finished = true
        try? handle?.close()
        handle = nil
        session?.finishTasksAndInvalidate()
        guard !stopped else { return }
        onProgress?(received)
        if let s = failStatus {
            onFinish?("le serveur refuse : HTTP \(s) (\(url.absoluteString))", gotBytes)
        } else if let w = writeError {
            onFinish?(w, gotBytes)
        } else if let error {
            onFinish?(AppLog.describe(error), gotBytes)
        } else {
            onFinish?(nil, gotBytes)
        }
    }
}

// MARK: entries from the catalogue

extension DownloadManager {
    /// A film to download (« Titre.mp4 »).
    nonisolated static func entry(movie m: MediaItem) -> DownloadItem {
        let ext = (m.ext.isEmpty ? m.url.urlExtension : m.ext).lowercased()
        return DownloadItem(id: m.id, name: m.name, fileName: movieFileName(m.name, ext: ext), url: m.url, ext: ext,
                            kind: .movie, logo: m.logo)
    }

    /// Episodes to download (« Série - S01E02 - Titre.mkv »), ordered for the next episode offline.
    nonisolated static func entries(series sr: Series, episodes: [Episode]) -> [DownloadItem] {
        episodes.enumerated().map { k, e in
            let ext = (e.ext.isEmpty ? e.url.urlExtension : e.ext).lowercased()
            return DownloadItem(id: "ep:\(e.id)", name: e.title,
                                fileName: episodeFileName(series: sr.name, season: e.season, number: e.num, title: e.rawTitle, ext: ext),
                                url: e.url, ext: ext, kind: .episode, seriesId: sr.id, seriesName: sr.name,
                                logo: e.image.isEmpty ? sr.cover : e.image, order: e.season * 10_000 + (Int(e.num) ?? k))
        }
    }
}
