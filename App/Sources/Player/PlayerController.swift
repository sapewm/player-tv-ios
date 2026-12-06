import AVFoundation
import MediaPlayer
import SwiftUI
import UIKit

/// A gauge shown while a finger changes the brightness or the volume.
struct Gauge: Equatable {
    enum Kind: Equatable { case brightness, volume }
    let kind: Kind
    let value: Double
}

/// Drives one playback: chooses the engine, resumes where the user stopped, saves the position every 5 s,
/// skips the intro on request, goes to the next episode during the end credits, switches to the other engine
/// when the first one can't read the stream, and reconnects after a cut (2 s, 5 s, 10 s, 30 s, 30 s: 5 tries).
/// v1.3: gestures (x2, rewind, brightness, volume, zapping, pinch), picture format, sleep timer, padlock,
/// subtitle delay (VLC), offline files, and the pause of the downloads while a network video plays.
@MainActor
final class PlayerController: ObservableObject {
    @Published private(set) var item: MediaItem
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var buffering = true
    @Published private(set) var failed = false
    @Published private(set) var engineGeneration = 0
    @Published var controlsVisible = true
    @Published var scrubbing: Double?
    @Published private(set) var speed: Double
    @Published private(set) var audioOptions: [TrackOption] = []
    @Published private(set) var subtitleOptions: [TrackOption] = []
    // v1.3
    @Published private(set) var reconnectAttempt = 0
    @Published private(set) var reconnecting = false
    @Published private(set) var boost = false
    @Published private(set) var rewinding = false
    @Published private(set) var gauge: Gauge?
    @Published private(set) var zapBanner: String?
    @Published private(set) var aspect: String
    @Published private(set) var videoSize: CGSize = .zero
    @Published private(set) var locked = false
    @Published private(set) var sleepChoice = 0          // 0 off, minutes, or -1 = end of the film / episode
    @Published private(set) var sleepDeadline: Date?
    @Published private(set) var sleepWarning = false
    @Published private(set) var subDelay: Double = 0
    @Published var shouldClose = false
    /// v1.5: true while the inline player of a page is shown full screen (same controller, same stream).
    @Published var fullscreen = false
    /// v1.5: the page that plays this video inline (nil: opened full screen directly).
    let host: String?
    private var ended = false

    private(set) var engine: PlaybackEngine
    private let model: AppModel
    private let queue: [MediaItem]
    private var timer: Timer?
    private var pendingStart: Double?
    private var startedAt = Date()
    private var readyLogged = false
    private var everPlayed = false
    private var triedOther = false
    private var triedTs = false
    private var hideTask: Task<Void, Never>?
    private var tick = 0
    private var autoNextArmed = false
    private var advancing = false
    private var queueIndex: Int?
    // For the log: waits for the stream (stalls), end of the video.
    private var stallStart: Date?
    private var stallLogged = false
    private var stallCount = 0
    private var stallTotal: Double = 0
    private var endLogged = false
    private var lastSeekAt = Date.distantPast
    // v1.3
    private var reconnectTask: Task<Void, Never>?
    private var reconnectedAt: Date?
    private var holdingNetwork = false
    private var rewindTimer: Timer?
    private var rewindPos: Double = 0
    private var gaugeTask: Task<Void, Never>?
    private var bannerTask: Task<Void, Never>?
    private var brightnessBefore: CGFloat?
    private var sleepWarned = false

    static let introEnd: Double = 90
    static let maxReconnects = 5
    /// 2 s, 5 s, 10 s, then 30 s (the CI may shorten them with -PTReconnectScale).
    static let reconnectDelays: [Double] = [2, 5, 10, 30, 30]
    /// A picture frozen this long (the stream doesn't come back) counts as a cut.
    static let stallLimit: Double = 15

    init(request: PlayRequest, model: AppModel, host: String? = nil) {
        self.model = model
        self.host = host
        self.item = request.item
        self.queue = request.queue
        self.speed = model.speed
        self.aspect = model.aspectMode
        self.engine = Engines.make(vlc: Engines.prefersVLC(Self.ext(of: request.item)), subtitles: (model.subsSize, model.subsBg))
        self.queueIndex = request.queue.firstIndex { $0.id == request.item.id }
    }

    static func ext(of item: MediaItem) -> String { item.ext.isEmpty ? item.url.urlExtension : item.ext }

    var isEpisode: Bool { item.kind == .episode }
    var isLive: Bool { item.kind == .live || duration <= 0 }
    var isLocal: Bool { item.url.hasPrefix(DownloadManager.scheme) }
    private var index: Int? { queueIndex }
    /// Live: ⏮ / ⏭ go to the previous / next channel of the list the channel was opened from.
    var canZap: Bool { item.kind == .live && queue.count > 1 }
    var nextItem: MediaItem? { index.flatMap { queue.indices.contains($0 + 1) ? queue[$0 + 1] : nil } }
    var previousItem: MediaItem? { index.flatMap { $0 > 0 ? queue[$0 - 1] : nil } }
    var showSkipIntro: Bool { !isLive && duration > 150 && position >= 2 && position < Self.introEnd }
    var inEnding: Bool { !isLive && duration > 300 && position > duration - Double(model.endingSec) && !showSkipIntro }
    /// x2 and rewind: films and episodes only (not live).
    var canSpeedGestures: Bool { (item.kind == .movie || item.kind == .episode) && duration > 0 }
    var canSubtitleDelay: Bool { engine.supportsSubtitleDelay }
    var previousChannel: MediaItem? {
        guard item.kind == .live, let p = model.previousLive, p.id != item.id else { return nil }
        return p
    }

    func begin() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        // No auto-lock during a video (AVPlayer does it alone, VLC does not).
        KeepAwake.set("lecture", true)
        setupRemoteCommands()
        if let s = UserDefaults.standard.string(forKey: "PTSleepSeconds"), let secs = Double(s) {
            // Screenshot runs: a timer of a few seconds, to show the warning and the stop.
            sleepChoice = 1
            sleepDeadline = Date().addingTimeInterval(secs)
            AppLog.i("Minuterie", "Minuterie de test : arrêt dans \(Int(secs)) s")
        }
        startCurrent()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.update() }
        }
        scheduleHide()
        if let demo = UserDefaults.standard.string(forKey: "PTPlayerDemo") { runDemo(demo) }
    }

    /// Screenshot runs only (-PTPlayerDemo): puts the player in a state a finger would give
    /// (the gestures themselves are driven by the UI test, which reads the « [Geste] » lines of the log).
    private func runDemo(_ demo: String) {
        let steps = demo.split(separator: ",").map(String.init)
        AppLog.i("Lecteur", "Démo des captures : \(demo)")
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard let self else { return }
            for step in steps {
                switch step {
                case "zap": self.zap(1)
                case "prev": self.zap(1); try? await Task.sleep(nanoseconds: 3_000_000_000); self.zap(1)
                case "lock": self.lock()
                case "x2": self.beginBoost()
                case "rewind": self.beginRewind()
                case "gauge": self.showGauge(.brightness, 0.7)
                case "fill", "zoom", "16:9", "4:3": self.setAspect(step)
                default: break
                }
            }
        }
    }

    func end() {
        guard !ended else { return }
        ended = true
        timer?.invalidate(); timer = nil
        hideTask?.cancel()
        reconnectTask?.cancel(); reconnectTask = nil
        rewindTimer?.invalidate(); rewindTimer = nil
        saveProgress()
        let stats = engine.statsSummary
        engine.stop()
        KeepAwake.set("lecture", false)
        removeRemoteCommands()
        restoreBrightness()
        if holdingNetwork { holdingNetwork = false; DownloadManager.shared.playbackEnded() }
        if stallLogged { stallCount += 1; stallTotal += stallStart.map { Date().timeIntervalSince($0) } ?? 0 }
        var text = "Lecteur fermé à \(TimeText.clock(position))" + (duration > 0 ? " / \(TimeText.clock(duration))" : "")
        text += stallCount == 0 ? " ; aucune coupure" : String(format: " ; %ld coupure(s), %.0f s d'attente au total", stallCount, stallTotal)
        if let stats { text += " ; \(stats)" }
        AppLog.i("Lecteur", text)
        AppLog.i("Mémoire", RunMonitor.memorySummary())
        RunMonitor.setPlaying(nil)
    }

    /// One connection on the account: a network video pauses the downloads, a local file doesn't.
    private func updateNetworkHold() {
        let net = !isLocal
        guard net != holdingNetwork else { return }
        holdingNetwork = net
        if net { DownloadManager.shared.playbackStarted() } else { DownloadManager.shared.playbackEnded() }
    }

    private func startCurrent(resume: Double? = nil) {
        failed = false
        buffering = true
        readyLogged = false
        startedAt = Date()
        stallStart = nil
        stallLogged = false
        endLogged = false
        autoNextArmed = false
        videoSize = .zero
        updateNetworkHold()
        model.liveOpened(item)
        if item.kind == .live { EPGStore.shared.request(item, priority: true) }
        if isLocal {
            let id = item.id, gen = engineGeneration
            Task {
                let url = await DownloadManager.shared.playableURL(id)
                guard gen == self.engineGeneration, self.item.id == id else { return }
                if let url {
                    self.launch(url, resume: resume, source: "fichier téléchargé")
                } else {
                    self.failed = true
                    self.buffering = false
                    AppLog.e("Lecteur", "Fichier téléchargé introuvable pour \(id) (supprimé de Photos ou de Fichiers ?)")
                }
            }
            return
        }
        guard let url = URL(string: item.url) else {
            failed = true
            AppLog.w("Lecteur", "Adresse de flux invalide pour \(item.id) : \(item.url)")
            return
        }
        launch(url, resume: resume, source: item.url)
    }

    private func launch(_ url: URL, resume: Double?, source: String) {
        pendingStart = resume ?? model.resumePosition(item.id)
        engine.applyLanguagePreferences(audio: model.audioLang, subtitles: model.subsLang)
        engine.setRate(Float(speed))
        engine.start(url: url)
        engine.applySubtitleStyle(size: model.subsSize, background: model.subsBg)
        engine.setForcedAspect(forcedRatio)
        if subDelay != 0 { engine.setSubtitleDelay(subDelay) }
        AppLog.i("Lecteur", "Lecture avec \(engine.name) (\(Self.ext(of: item))) : \(source)"
                 + (pendingStart.map { ", reprise à \(TimeText.clock($0))" } ?? ""))
        RunMonitor.setPlaying("« \(item.name) » (\(item.kind.rawValue), \(engine.name), \(Self.ext(of: item)))")
    }

    private func switchEngine(vlc: Bool, url: String? = nil) {
        engine.stop()
        engine = Engines.make(vlc: vlc, subtitles: (model.subsSize, model.subsBg))
        if let url { item = item.with(url: url, ext: url.urlExtension) }
        engineGeneration += 1
        startCurrent()
    }

    private func update() {
        let e = engine
        updateSleep()
        if reconnectTask != nil || failed { return }
        if e.hasFailed {
            handleFailure("erreur du flux")
            return
        }
        isPlaying = e.isPlaying
        buffering = e.isBuffering && !e.isPlaying
        duration = e.duration
        if scrubbing == nil && !rewinding { position = e.position }
        let vs = e.videoSize
        if vs != videoSize && vs.width > 0 && vs.height > 0 {
            if videoSize == .zero, forcedRatio != nil { e.setForcedAspect(forcedRatio) }   // VLC: once the picture is known
            videoSize = vs
        }
        if e.isPlaying, let start = pendingStart, duration > 0 {
            pendingStart = nil
            e.seek(to: start)
        }
        if e.isPlaying && !readyLogged {
            readyLogged = true
            everPlayed = true
            AppLog.i("Lecteur", String(format: "Vidéo prête en %.1f s", Date().timeIntervalSince(startedAt)))
            // The controls shown at the opening hide 4.5 s after the picture starts (a slow start left them up).
            if controlsVisible && !locked { scheduleHide() }
        }
        // A reconnection that holds 10 s: the counter goes back to zero.
        if let r = reconnectedAt, e.isPlaying, Date().timeIntervalSince(r) > 10 {
            AppLog.i("Lecteur", "Reconnexion réussie (lecture stable depuis 10 s)")
            reconnectedAt = nil
            reconnectAttempt = 0
            reconnecting = false
        }
        // A stream that never starts (no error reported, nothing after 25 s; 10 s during a reconnection, where the
        // stream already played): other engine, then reconnection. VLC reports no error on a refused .ts.
        let noData: Double = reconnectAttempt > 0 ? 10 : 25
        if !readyLogged && Date().timeIntervalSince(startedAt) > noData {
            AppLog.w("Lecteur", "\(e.name) : rien reçu en \(Int(noData)) s")
            handleFailure("rien reçu en \(Int(noData)) s")
            return
        }
        if readyLogged { trackStalls(e) }
        if !endLogged, !isLive, duration > 0, position >= duration - 1.5, !e.isPlaying, !e.isBuffering {
            endLogged = true
            AppLog.i("Lecteur", "Fin de la vidéo (\(TimeText.clock(duration)))")
        }
        tick += 1
        if tick % 10 == 0 { saveProgress() }
        if tick % 4 == 0 { refreshTracks() }
        if tick % 10 == 1 { updateNowPlaying() }
        if tick % 120 == 0, item.kind == .live { EPGStore.shared.request(item, priority: true) }
        // End credits: arm once the video has been seen before the credits, then go to the next episode
        // (not when the sleep timer stops at the end of this episode). v1.5: not while paused either (a paused
        // video moved into the credits with the bar stays on this episode until ▶).
        if isEpisode && duration > 0 && position > 1 && position < duration - Double(model.endingSec) { autoNextArmed = true }
        if inEnding && autoNextArmed && nextItem != nil && !advancing && scrubbing == nil && sleepChoice != -1 && e.isPlaying {
            advancing = true
            AppLog.i("Lecteur", "Générique de fin : épisode suivant")
            goNext()
        }
    }

    /// A wait for the stream of more than 1.5 s once the video has started: logged, with how long it lasted.
    /// Frozen 15 s: reconnection.
    private func trackStalls(_ e: PlaybackEngine) {
        if e.isBuffering && !e.isPlaying && !rewinding {
            if stallStart == nil { stallStart = Date() }
            if !stallLogged, let s = stallStart, Date().timeIntervalSince(s) >= 1.5 {
                stallLogged = true
                let afterSeek = s.timeIntervalSince(lastSeekAt) < 2
                AppLog.w("Lecteur", (afterSeek ? "Chargement après un déplacement" : "Coupure : la vidéo attend le flux")
                         + " à \(TimeText.clock(position)) (\(e.name))")
            }
            if let s = stallStart, Date().timeIntervalSince(s) >= Self.stallLimit {
                stallCount += 1
                stallTotal += Date().timeIntervalSince(s)
                stallStart = nil
                stallLogged = false
                scheduleReconnect("image figée depuis \(Int(Self.stallLimit)) s")
            }
        } else if let s = stallStart {
            if stallLogged {
                let d = Date().timeIntervalSince(s)
                stallCount += 1
                stallTotal += d
                AppLog.i("Lecteur", String(format: "Lecture repartie après %.1f s d'attente", d))
            }
            stallStart = nil
            stallLogged = false
        }
    }

    private func handleFailure(_ why: String) {
        let ext = Self.ext(of: item)
        let otherIsVLC = !(engine is AVEngine) ? false : Engines.vlcAvailable
        if !everPlayed && !isLocal {
            if !triedTs, item.kind == .live, ext == "m3u8", item.url.contains("/live/"), Engines.vlcAvailable {
                // Xtream live in HLS refused: the same channel in raw MPEG-TS, read by VLC.
                triedTs = true
                AppLog.w("Lecteur", "HLS refusé : essai du flux .ts avec VLC")
                switchEngine(vlc: true, url: String(item.url.dropLast(4)) + "ts")
                return
            }
            if !triedOther && (otherIsVLC || !(engine is AVEngine)) {
                triedOther = true
                AppLog.w("Lecteur", "\(engine.name) ne lit pas ce flux : essai avec \(otherIsVLC ? "VLC" : "AVPlayer")")
                switchEngine(vlc: otherIsVLC)
                return
            }
        }
        scheduleReconnect(why)
    }

    /// Automatic reconnection: 2 s, 5 s, 10 s, 30 s, 30 s, then the error with « Réessayer ».
    private func scheduleReconnect(_ why: String) {
        guard reconnectTask == nil, !failed else { return }
        if reconnectAttempt >= Self.maxReconnects {
            failed = true
            buffering = false
            reconnecting = false
            controlsVisible = true
            AppLog.e("Lecteur", "Lecture impossible après \(Self.maxReconnects) essais de reconnexion (\(why)) : \(item.url)")
            return
        }
        reconnectAttempt += 1
        reconnecting = true
        buffering = true
        let scale = UserDefaults.standard.double(forKey: "PTReconnectScale")
        let delay = Self.reconnectDelays[reconnectAttempt - 1] * (scale > 0 ? scale : 1)
        let resumeAt: Double? = (!isLive && position > 1) ? position : nil
        AppLog.w("Lecteur", "Coupure (\(why)) : reconnexion \(reconnectAttempt)/\(Self.maxReconnects) dans \(Int(delay.rounded())) s"
                 + (resumeAt.map { ", reprise à \(TimeText.clock($0))" } ?? "") + " — \(item.url)")
        engine.stop()
        // The engine that suits the address now in use (after the .ts fallback, VLC even if AVPlayer was tried last).
        let vlc = !(engine is AVEngine) || Engines.prefersVLC(Self.ext(of: item))
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.reconnectTask = nil
            self.reconnectedAt = Date()
            self.engine = Engines.make(vlc: vlc, subtitles: (self.model.subsSize, self.model.subsBg))
            self.engineGeneration += 1
            self.startCurrent(resume: resumeAt)
        }
    }

    func retry() {
        AppLog.i("Lecteur", "Réessayer")
        reconnectTask?.cancel(); reconnectTask = nil
        reconnectAttempt = 0
        reconnecting = false
        reconnectedAt = nil
        triedOther = false
        triedTs = false
        everPlayed = false
        failed = false
        switchEngine(vlc: Engines.prefersVLC(Self.ext(of: item)))
    }

    private func saveProgress() {
        guard item.kind != .live, duration > 0, position > 0 else { return }
        model.saveProgress(item.id, position: position, duration: duration)
    }

    // MARK: user actions

    func togglePlay() {
        if isPlaying { engine.pause() } else { engine.play() }
        isPlaying.toggle()
        poke()
    }

    func seek(to t: Double) {
        let target = duration > 0 ? min(max(t, 0), duration - 1) : max(t, 0)
        lastSeekAt = Date()
        engine.seek(to: target)
        position = target
        poke()
    }

    func jump(_ delta: Double) { seek(to: position + delta) }

    func skipIntro() { seek(to: Self.introEnd) }

    func setSpeed(_ s: Double) {
        AppLog.i("Lecteur", "Vitesse : x\(s)")
        speed = s
        model.speed = s
        engine.setRate(Float(s))
        poke()
    }

    func goNext() { if let n = nextItem { AppLog.i("Lecteur", "Suivant ⏭"); open(n) } }
    func goPrevious() { if let p = previousItem { AppLog.i("Lecteur", "Précédent ⏮"); open(p) } }

    func goPreviousChannel() {
        guard let p = previousChannel else { return }
        AppLog.i("Lecteur", "Chaîne précédente : « \(p.name) »")
        open(p)
        showBanner(p)
    }

    private func open(_ next: MediaItem) {
        saveProgress()
        if let stats = engine.statsSummary { AppLog.i("Lecteur", "Fin de « \(item.name) » : \(stats)") }
        engine.stop()
        reconnectTask?.cancel(); reconnectTask = nil
        reconnectAttempt = 0
        reconnecting = false
        reconnectedAt = nil
        model.recordOpen(next)
        item = next
        queueIndex = queue.firstIndex { $0.id == next.id }
        triedOther = false
        triedTs = false
        everPlayed = false
        engine = Engines.make(vlc: Engines.prefersVLC(Self.ext(of: next)), subtitles: (model.subsSize, model.subsBg))
        engineGeneration += 1
        position = 0
        duration = 0
        advancing = false
        if sleepChoice == -1 { sleepWarned = false }
        startCurrent()
        poke()
    }

    private func refreshTracks() {
        let a = engine.audioTracks(), s = engine.subtitleTracks()
        if a != audioOptions { audioOptions = a }
        if s != subtitleOptions { subtitleOptions = s }
    }

    func selectAudio(_ id: String) {
        AppLog.i("Lecteur", "Piste audio choisie : \(audioOptions.first { $0.id == id }?.name ?? id)")
        engine.selectAudio(id); refreshTracks(); poke()
    }
    func selectSubtitle(_ id: String?) {
        AppLog.i("Lecteur", "Sous-titres : \(id.flatMap { i in subtitleOptions.first { $0.id == i }?.name } ?? "aucun")")
        engine.selectSubtitle(id); refreshTracks(); poke()
    }

    /// ±0.5 s, VLC only (AVPlayer has no subtitle delay).
    func adjustSubtitleDelay(_ delta: Double) {
        subDelay = (subDelay + delta * 10).rounded() / 10
        engine.setSubtitleDelay(subDelay)
        AppLog.i("Lecteur", String(format: "Décalage des sous-titres : %+.1f s", subDelay))
        poke()
    }

    func startPiP() {
        AppLog.i("Lecteur", "Image dans l'image demandée")
        engine.pipController?.startPictureInPicture()
    }
    var canPiP: Bool { engine.pipController != nil }

    /// Double tap on the video: left third −10 s, right third +10 s, middle play / pause.
    func doubleTap(at fraction: Double) {
        if isLive || fraction > 0.35 && fraction < 0.65 {
            togglePlay()
        } else {
            jump(fraction <= 0.35 ? -10 : 10)
        }
    }

    // MARK: gestures (v1.3)

    /// Finger held on the right half: x2 while it stays.
    func beginBoost() {
        guard canSpeedGestures, !boost, !rewinding else { return }
        boost = true
        engine.setRate(2)
        if !engine.isPlaying { engine.play() }
        AppLog.i("Geste", "Doigt maintenu à droite : lecture x2 à \(TimeText.clock(position))")
    }

    func endBoost() {
        guard boost else { return }
        boost = false
        engine.setRate(Float(speed))
        AppLog.i("Geste", "Doigt levé : vitesse remise à x\(speed) à \(TimeText.clock(position))")
    }

    /// Finger held on the left half: the picture stops and the position goes back 2 s per second; the picture
    /// is updated every 2 s on a stream (to spare the server), every 0.5 s on a downloaded file.
    func beginRewind() {
        guard canSpeedGestures, !rewinding, !boost else { return }
        rewinding = true
        engine.pause()
        rewindPos = position
        let step = isLocal ? 0.5 : 2.0
        AppLog.i("Geste", "Doigt maintenu à gauche : recul x2 depuis \(TimeText.clock(position)) (image toutes les \(step) s)")
        rewindTimer = Timer.scheduledTimer(withTimeInterval: step, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.rewinding else { return }
                self.rewindPos = max(self.rewindPos - 2 * step, 0)
                self.position = self.rewindPos
                self.lastSeekAt = Date()
                self.engine.seek(to: self.rewindPos)
            }
        }
    }

    func endRewind() {
        guard rewinding else { return }
        rewindTimer?.invalidate(); rewindTimer = nil
        rewinding = false
        lastSeekAt = Date()
        engine.seek(to: rewindPos)
        engine.play()
        position = rewindPos
        AppLog.i("Geste", "Doigt levé : lecture reprise à \(TimeText.clock(rewindPos))")
    }

    func rememberBrightness(_ b: CGFloat) {
        if brightnessBefore == nil { brightnessBefore = b }
    }

    private func restoreBrightness() {
        guard let b = brightnessBefore else { return }
        UIScreen.main.brightness = b
        AppLog.i("Geste", "Luminosité remise à \(Int((b * 100).rounded())) % en quittant le lecteur")
        brightnessBefore = nil
    }

    func showGauge(_ kind: Gauge.Kind, _ value: Double) {
        gaugeTask?.cancel()
        gauge = Gauge(kind: kind, value: min(max(value, 0), 1))
    }

    func hideGaugeSoon() {
        gaugeTask?.cancel()
        gaugeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            if !Task.isCancelled { self?.gauge = nil }
        }
    }

    func logGesture(_ text: String) { AppLog.i("Geste", text) }

    /// Swipe left / right on a live channel: next / previous channel of the list.
    func zap(_ direction: Int) {
        guard item.kind == .live, queue.count > 1 else { return }
        guard let target = direction > 0 ? nextItem : previousItem else { return }
        AppLog.i("Geste", "Glisser \(direction > 0 ? "à gauche : chaîne suivante" : "à droite : chaîne précédente de la liste") « \(target.name) »")
        open(target)
        showBanner(target)
    }

    private func showBanner(_ it: MediaItem) {
        let n = queue.firstIndex { $0.id == it.id }.map { "\($0 + 1) · " } ?? ""
        zapBanner = n + it.name
        bannerTask?.cancel()
        bannerTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if !Task.isCancelled { self?.zapBanner = nil }
        }
    }

    /// Pinch: out = fill the screen, in = fit.
    func pinch(out: Bool) {
        let target = out ? "fill" : "fit"
        guard target != aspect else { return }
        AppLog.i("Geste", "Pincer : \(out ? "remplir l'écran" : "ajuster")")
        setAspect(target)
    }

    // MARK: picture format, padlock, sleep timer

    static let aspectModes = ["fit", "fill", "zoom", "16:9", "4:3"]

    /// 16:9 and 4:3 stretch the picture to that shape; the other formats keep the picture's own shape.
    var forcedRatio: String? { aspect == "16:9" || aspect == "4:3" ? aspect : nil }

    func setAspect(_ m: String) {
        aspect = m
        model.aspectMode = m
        engine.setForcedAspect(forcedRatio)
        AppLog.i("Lecteur", "Format d'image : \(m)")
        poke()
    }

    func lock() {
        locked = true
        controlsVisible = false
        hideTask?.cancel()
        AppLog.i("Lecteur", "Écran verrouillé (cadenas)")
    }

    func unlock() {
        locked = false
        AppLog.i("Lecteur", "Écran déverrouillé (appui long sur le cadenas)")
        poke()
    }

    /// 0 off, 30 / 60 / 90 minutes, -1 end of the film or episode.
    func setSleep(_ choice: Int) {
        sleepChoice = choice
        sleepWarned = false
        sleepWarning = false
        sleepDeadline = choice > 0 ? Date().addingTimeInterval(Double(choice) * 60) : nil
        AppLog.i("Minuterie", choice == 0 ? "Minuterie désactivée" : (choice > 0 ? "Arrêt dans \(choice) min" : "Arrêt à la fin de « \(item.name) »"))
        poke()
    }

    /// « Continuer » on the warning: the timer is turned off.
    func sleepContinue() {
        AppLog.i("Minuterie", "« Continuer » : minuterie annulée")
        setSleep(0)
    }

    private func updateSleep() {
        var left: Double?
        if let d = sleepDeadline { left = d.timeIntervalSinceNow }
        if sleepChoice == -1, !isLive, duration > 0 { left = (duration - position) / max(speed, 0.5) }
        guard let l = left else { if sleepWarning { sleepWarning = false }; return }
        let warn = l <= 60
        if warn != sleepWarning { sleepWarning = warn }
        if warn && !sleepWarned {
            sleepWarned = true
            AppLog.i("Minuterie", "Arrêt dans 1 min (bandeau « Continuer » affiché)")
        }
        let ended = sleepChoice == -1 ? (endLogged || l <= 0.6) : l <= 0
        if ended && !shouldClose {
            AppLog.i("Minuterie", "Minuterie : lecture arrêtée, lecteur fermé")
            engine.pause()
            sleepDeadline = nil
            shouldClose = true
        }
    }

    // MARK: lock screen and Control Center

    private var commandTargets: [(MPRemoteCommand, Any)] = []

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        func add(_ cmd: MPRemoteCommand, _ label: String, _ action: @escaping (PlayerController) -> Void) {
            cmd.isEnabled = true
            let t = cmd.addTarget { [weak self] _ in
                Task { @MainActor in
                    AppLog.i("Lecteur", "Commande extérieure (écran verrouillé, centre de contrôle, écouteurs) : \(label)")
                    if let self { action(self) }
                }
                return .success
            }
            commandTargets.append((cmd, t))
        }
        add(c.playCommand, "lecture") { $0.engine.play(); $0.isPlaying = true }
        add(c.pauseCommand, "pause") { $0.engine.pause(); $0.isPlaying = false }
        add(c.togglePlayPauseCommand, "lecture / pause") { $0.togglePlay() }
        add(c.nextTrackCommand, "suivant") { $0.goNext() }
        add(c.previousTrackCommand, "précédent") { $0.goPrevious() }
    }

    private func removeRemoteCommands() {
        for (cmd, t) in commandTargets { cmd.removeTarget(t) }
        commandTargets = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func updateNowPlaying() {
        var info: [String: Any] = [MPMediaItemPropertyTitle: item.name, MPNowPlayingInfoPropertyIsLiveStream: isLive,
                                   MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? speed : 0.0]
        if !item.categoryName.isEmpty { info[MPMediaItemPropertyAlbumTitle] = item.categoryName }
        if !isLive {
            info[MPMediaItemPropertyPlaybackDuration] = duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: controls visibility

    func toggleControls() {
        guard !locked else { return }
        controlsVisible.toggle()
        if controlsVisible { scheduleHide() }
    }

    /// v1.5, inline player: a single touch shows or hides the controls (logged: the UI test reads it).
    func inlineTap() {
        toggleControls()
        AppLog.i("Geste", "Toucher sur la vidéo intégrée : commandes " + (controlsVisible ? "affichées" : "cachées"))
    }

    /// Any touch on a control keeps the controls up for another 4.5 s.
    func poke() {
        guard !locked else { return }
        controlsVisible = true
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        if model.demoScreen != nil && UserDefaults.standard.string(forKey: "PTHideControls") == nil { return }   // screenshots: keep them
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard !Task.isCancelled, let self else { return }
            if self.isPlaying && self.scrubbing == nil && !self.failed { self.controlsVisible = false }
        }
    }
}
