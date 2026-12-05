import AVFoundation
import MediaPlayer
import SwiftUI
import UIKit

/// Drives one playback: chooses the engine, resumes where the user stopped, saves the position every 5 s,
/// skips the intro on request, goes to the next episode during the end credits, and switches to the other
/// engine when the first one can't read the stream.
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

    private(set) var engine: PlaybackEngine
    private let model: AppModel
    private let queue: [MediaItem]
    private var timer: Timer?
    private var pendingStart: Double?
    private var startedAt = Date()
    private var readyLogged = false
    private var triedOther = false
    private var triedTs = false
    private var hideTask: Task<Void, Never>?
    private var tick = 0
    private var autoNextArmed = false
    private var advancing = false
    private var queueIndex: Int?

    static let introEnd: Double = 90

    init(request: PlayRequest, model: AppModel) {
        self.model = model
        self.item = request.item
        self.queue = request.queue
        self.speed = model.speed
        self.engine = Engines.make(vlc: Engines.prefersVLC(Self.ext(of: request.item)))
        self.queueIndex = request.queue.firstIndex { $0.id == request.item.id }
    }

    static func ext(of item: MediaItem) -> String { item.ext.isEmpty ? item.url.urlExtension : item.ext }

    var isEpisode: Bool { item.kind == .episode }
    var isLive: Bool { item.kind == .live || duration <= 0 }
    private var index: Int? { queueIndex }
    /// Live: ⏮ / ⏭ go to the previous / next channel of the list the channel was opened from.
    var canZap: Bool { item.kind == .live && queue.count > 1 }
    var nextItem: MediaItem? { index.flatMap { queue.indices.contains($0 + 1) ? queue[$0 + 1] : nil } }
    var previousItem: MediaItem? { index.flatMap { $0 > 0 ? queue[$0 - 1] : nil } }
    var showSkipIntro: Bool { !isLive && duration > 150 && position >= 2 && position < Self.introEnd }
    var inEnding: Bool { !isLive && duration > 300 && position > duration - Double(model.endingSec) && !showSkipIntro }

    func begin() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        // No auto-lock during a video (AVPlayer does it alone, VLC does not).
        UIApplication.shared.isIdleTimerDisabled = true
        setupRemoteCommands()
        startCurrent()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.update() }
        }
        scheduleHide()
    }

    func end() {
        timer?.invalidate(); timer = nil
        hideTask?.cancel()
        saveProgress()
        engine.stop()
        UIApplication.shared.isIdleTimerDisabled = false
        removeRemoteCommands()
        AppLog.i("Lecteur", "Lecteur fermé à \(TimeText.clock(position))" + (duration > 0 ? " / \(TimeText.clock(duration))" : ""))
    }

    private func startCurrent() {
        guard let url = URL(string: item.url) else {
            failed = true
            AppLog.w("Lecteur", "Adresse de flux invalide pour \(item.id)")
            return
        }
        failed = false
        buffering = true
        readyLogged = false
        startedAt = Date()
        autoNextArmed = false
        pendingStart = model.resumePosition(item.id)
        engine.applyLanguagePreferences(audio: model.audioLang, subtitles: model.subsLang)
        engine.setRate(Float(speed))
        engine.start(url: url)
        AppLog.i("Lecteur", "Lecture avec \(engine.name) (\(Self.ext(of: item)))" + (pendingStart.map { ", reprise à \(TimeText.clock($0))" } ?? ""))
    }

    private func switchEngine(vlc: Bool, url: String? = nil) {
        engine.stop()
        engine = Engines.make(vlc: vlc)
        if let url { item = MediaItem(id: item.id, name: item.name, url: url, logo: item.logo, categoryId: item.categoryId,
                                      categoryName: item.categoryName, kind: item.kind, added: item.added, seriesId: item.seriesId,
                                      ext: url.urlExtension) }
        engineGeneration += 1
        startCurrent()
    }

    private func update() {
        let e = engine
        if e.hasFailed {
            handleFailure()
            return
        }
        isPlaying = e.isPlaying
        buffering = e.isBuffering && !e.isPlaying
        duration = e.duration
        if scrubbing == nil { position = e.position }
        if e.isPlaying, let start = pendingStart, duration > 0 {
            pendingStart = nil
            e.seek(to: start)
        }
        if e.isPlaying && !readyLogged {
            readyLogged = true
            AppLog.i("Lecteur", String(format: "Vidéo prête en %.1f s", Date().timeIntervalSince(startedAt)))
        }
        // A stream that never starts (no error reported, nothing after 25 s): try the other engine.
        if !readyLogged && Date().timeIntervalSince(startedAt) > 25 { handleFailure() }
        tick += 1
        if tick % 10 == 0 { saveProgress() }
        if tick % 4 == 0 { refreshTracks() }
        if tick % 10 == 1 { updateNowPlaying() }
        // End credits: arm once the video has been seen before the credits, then go to the next episode.
        if isEpisode && duration > 0 && position > 1 && position < duration - Double(model.endingSec) { autoNextArmed = true }
        if inEnding && autoNextArmed && nextItem != nil && !advancing && scrubbing == nil {
            advancing = true
            AppLog.i("Lecteur", "Générique de fin : épisode suivant")
            goNext()
        }
    }

    private func handleFailure() {
        let ext = Self.ext(of: item)
        let otherIsVLC = !(engine is AVEngine) ? false : Engines.vlcAvailable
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
        if !failed {
            failed = true
            buffering = false
            controlsVisible = true
            AppLog.e("Lecteur", "Lecture impossible (\(ext))")
        }
    }

    func retry() {
        triedOther = false
        triedTs = false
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
        engine.seek(to: target)
        position = target
        poke()
    }

    func jump(_ delta: Double) { seek(to: position + delta) }

    func skipIntro() { seek(to: Self.introEnd) }

    func setSpeed(_ s: Double) {
        speed = s
        model.speed = s
        engine.setRate(Float(s))
        poke()
    }

    func goNext() { if let n = nextItem { open(n) } }
    func goPrevious() { if let p = previousItem { open(p) } }

    private func open(_ next: MediaItem) {
        saveProgress()
        engine.stop()
        model.recordOpen(next)
        item = next
        queueIndex = queue.firstIndex { $0.id == next.id }
        triedOther = false
        triedTs = false
        engine = Engines.make(vlc: Engines.prefersVLC(Self.ext(of: next)))
        engineGeneration += 1
        position = 0
        duration = 0
        advancing = false
        startCurrent()
        poke()
    }

    private func refreshTracks() {
        let a = engine.audioTracks(), s = engine.subtitleTracks()
        if a != audioOptions { audioOptions = a }
        if s != subtitleOptions { subtitleOptions = s }
    }

    func selectAudio(_ id: String) { engine.selectAudio(id); refreshTracks(); poke() }
    func selectSubtitle(_ id: String?) { engine.selectSubtitle(id); refreshTracks(); poke() }

    func startPiP() { engine.pipController?.startPictureInPicture() }
    var canPiP: Bool { engine.pipController != nil }

    /// Double tap on the video: left third −10 s, right third +10 s, middle play / pause.
    func doubleTap(at fraction: Double) {
        if isLive || fraction > 0.35 && fraction < 0.65 {
            togglePlay()
        } else {
            jump(fraction <= 0.35 ? -10 : 10)
        }
    }

    // MARK: lock screen and Control Center

    private var commandTargets: [(MPRemoteCommand, Any)] = []

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        func add(_ cmd: MPRemoteCommand, _ action: @escaping (PlayerController) -> Void) {
            cmd.isEnabled = true
            let t = cmd.addTarget { [weak self] _ in
                Task { @MainActor in if let self { action(self) } }
                return .success
            }
            commandTargets.append((cmd, t))
        }
        add(c.playCommand) { $0.engine.play(); $0.isPlaying = true }
        add(c.pauseCommand) { $0.engine.pause(); $0.isPlaying = false }
        add(c.togglePlayPauseCommand) { $0.togglePlay() }
        add(c.nextTrackCommand) { $0.goNext() }
        add(c.previousTrackCommand) { $0.goPrevious() }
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
        controlsVisible.toggle()
        if controlsVisible { scheduleHide() }
    }

    /// Any touch on a control keeps the controls up for another 4.5 s.
    func poke() {
        controlsVisible = true
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        if model.demoScreen != nil { return }   // screenshot mode: keep the controls on screen
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard !Task.isCancelled, let self else { return }
            if self.isPlaying && self.scrubbing == nil && !self.failed { self.controlsVisible = false }
        }
    }
}
