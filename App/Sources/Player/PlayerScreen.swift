import AVKit
import SwiftUI
import UIKit

/// Full-screen player. A touch on the video shows or hides the controls; every touch on a control keeps
/// them up for 4.5 s. On iPhone the screen turns to landscape while a video is open.
/// v1.5: it also shows the inline player of a film or episode page full screen (`request.shared`): the same
/// controller (stream, position, pause), which the page keeps when this screen closes.
struct PlayerScreen: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var ctl: PlayerController
    private let shared: Bool

    init(request: PlayRequest, model: AppModel) {
        _ctl = StateObject(wrappedValue: request.shared ?? PlayerController(request: request, model: model))
        shared = request.shared != nil
    }

    private var s: Strings { model.s }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            EngineHost(view: ctl.engine.videoView, generation: ctl.engineGeneration, aspect: ctl.aspect, videoSize: ctl.videoSize,
                       active: !shared || ctl.fullscreen)
                .ignoresSafeArea()
            GestureLayer(ctl: ctl, locked: ctl.locked).ignoresSafeArea()
            if ctl.buffering && !ctl.failed {
                VStack(spacing: 14) {
                    ProgressView().progressViewStyle(.circular).tint(.white).scaleEffect(1.5)
                    if ctl.reconnecting && !(ctl.controlsVisible && !ctl.locked) { reconnectLabel }
                }
                .allowsHitTesting(false)
            }
            if ctl.failed { failurePanel }
            if ctl.controlsVisible && !ctl.locked { controls.transition(.opacity) }
            // With the controls up, the reconnection counter goes under the top bar (the centre has the buttons).
            if ctl.reconnecting && !ctl.failed && ctl.controlsVisible && !ctl.locked {
                reconnectLabel.padding(.top, 76).frame(maxHeight: .infinity, alignment: .top).allowsHitTesting(false)
            }
            if !ctl.locked { pills }
            overlays
            if ctl.locked { lockOverlay }
        }
        .animation(.easeInOut(duration: 0.2), value: ctl.controlsVisible)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
        .onAppear {
            if !shared { ctl.begin() }
            if UIDevice.current.userInterfaceIdiom == .phone { Orientation.lock(.landscape, rotateTo: .landscapeRight) }
        }
        .onDisappear {
            if shared {
                // Back to the page: the inline player keeps playing (or stays paused) where this screen left it.
                ctl.fullscreen = false
                if model.inline === ctl {
                    AppLog.i("Intégré", "Retour à la lecture dans la page à \(TimeText.clock(ctl.position))" + (ctl.isPlaying ? "" : " (en pause)"))
                } else {
                    ctl.end()
                }
            } else {
                ctl.end()
            }
            if UIDevice.current.userInterfaceIdiom == .phone { Orientation.lock(.allButUpsideDown, rotateTo: .portrait) }
        }
        .onChange(of: ctl.shouldClose) { close in if close { self.close() } }
    }

    private var t: Tx { model.t }

    private var reconnectLabel: some View {
        Text(t.reconnecting(ctl.reconnectAttempt, PlayerController.maxReconnects))
            .font(.subheadline.bold()).foregroundColor(.white)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(Capsule().fill(Color.black.opacity(0.6)))
            .accessibilityIdentifier("reconnecting")
    }

    // MARK: v1.3 overlays

    /// x2 / rewind badge, brightness / volume gauge, channel banner, sleep-timer warning.
    private var overlays: some View {
        ZStack {
            VStack {
                if ctl.boost || ctl.rewinding {
                    Text(ctl.boost ? t.x2 : t.rewind2)
                        .font(.headline.monospacedDigit()).foregroundColor(.white)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(Capsule().fill(Color.black.opacity(0.6)))
                        .accessibilityIdentifier(ctl.boost ? "badge-x2" : "badge-rewind")
                        .padding(.top, 24)
                }
                if let b = ctl.zapBanner {
                    Text(b).font(.title3.bold()).foregroundColor(.white).lineLimit(1)
                        .padding(.horizontal, 20).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.65)))
                        .accessibilityIdentifier("zap-banner")
                        .padding(.top, 24)
                }
                Spacer()
                if ctl.sleepWarning && !ctl.shouldClose {
                    HStack(spacing: 14) {
                        Image(systemName: "moon.zzz.fill").foregroundColor(Brand.lagon)
                        Text(t.sleepSoon).font(.headline).foregroundColor(.white)
                        Button(t.sleepContinue) { ctl.sleepContinue() }
                            .buttonStyle(PillButtonStyle(filled: true))
                            .accessibilityIdentifier("sleep-continue")
                    }
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(Capsule().fill(Color(hex: 0x131A2B, alpha: 0.92)))
                    .accessibilityIdentifier("sleep-banner")
                    .padding(.bottom, ctl.controlsVisible ? 110 : 40)
                }
            }
            if let g = ctl.gauge {
                HStack {
                    if g.kind == .brightness { Spacer() }
                    GaugeView(gauge: g).padding(.horizontal, 48)
                    if g.kind == .volume { Spacer() }
                }
                .environment(\.layoutDirection, .leftToRight)
                .allowsHitTesting(false)
            }
        }
    }

    /// Locked screen: only the padlock answers, to a long press.
    private var lockOverlay: some View {
        LockOverlay(hint: t.unlockHint) { ctl.unlock() }
    }

    private func close() {
        if shared { model.leaveFullscreen() } else { model.nowPlaying = nil }
    }

    // MARK: pieces

    private var failurePanel: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 40)).foregroundColor(Brand.lagon)
            Text(s.playbackError).font(.title3.bold()).foregroundColor(.white)
            Text(s.playbackErrorHint).font(.subheadline).foregroundColor(.white.opacity(0.75)).multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button(s.retry) { ctl.retry() }.buttonStyle(PillButtonStyle(filled: true))
                Button(s.back) { close() }.buttonStyle(PillButtonStyle(filled: false))
            }
        }
        .padding(24)
        .frame(maxWidth: 420)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(hex: 0x131A2B, alpha: 0.95)))
    }

    private var pills: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                if ctl.showSkipIntro {
                    Button(s.skipIntro) { ctl.skipIntro() }.buttonStyle(PillButtonStyle(filled: true))
                } else if ctl.inEnding {
                    if ctl.nextItem != nil {
                        Button { ctl.goNext() } label: { Label(s.nextEpisode, systemImage: "forward.end.fill") }
                            .buttonStyle(PillButtonStyle(filled: true))
                    }
                }
            }
            .padding(.trailing, 28)
            .padding(.bottom, ctl.controlsVisible ? 96 : 36)
        }
    }

    private var controls: some View {
        ZStack {
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom).frame(height: 110)
                Spacer()
                LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom).frame(height: 150)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack {
                topBar
                Spacer()
                centerButtons
                Spacer()
                bottomBar
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            Button { close() } label: {
                Image(systemName: model.isRTL ? "chevron.right" : "chevron.left").font(.title2.weight(.semibold))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(s.back)
            VStack(alignment: .leading, spacing: 2) {
                Text(ctl.item.name).font(.headline).lineLimit(1)
                if !ctl.item.categoryName.isEmpty {
                    Text(ctl.item.categoryName).font(.caption).foregroundColor(.white.opacity(0.7)).lineLimit(1)
                }
            }
            Spacer()
            Button { ctl.lock() } label: { Image(systemName: "lock.open").font(.title3).frame(width: 44, height: 44) }
                .accessibilityLabel(t.lockScreen)
                .accessibilityIdentifier("lock")
            optionsMenu
            if ctl.canPiP {
                Button { ctl.startPiP() } label: { Image(systemName: "pip.enter").font(.title3).frame(width: 44, height: 44) }
                    .accessibilityLabel(s.pip)
            }
            RoutePicker().frame(width: 44, height: 44)
        }
        .foregroundColor(.white)
    }

    private var centerButtons: some View {
        HStack(spacing: 34) {
            if ctl.isEpisode || ctl.canZap {
                roundButton("backward.end.fill", s.prevEpisode, enabled: ctl.previousItem != nil) { ctl.goPrevious() }
            }
            if !ctl.isLive { roundButton("gobackward.10", s.live10Back) { ctl.jump(-10) } }
            Button { ctl.togglePlay() } label: {
                Image(systemName: ctl.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 34, weight: .bold))
                    .foregroundColor(Brand.ink).frame(width: 76, height: 76).background(Circle().fill(Brand.lagon))
            }
            .accessibilityLabel(ctl.isPlaying ? s.pause : s.play)
            .accessibilityIdentifier("player-playpause")
            if !ctl.isLive { roundButton("goforward.10", s.live10Fwd) { ctl.jump(10) } }
            if ctl.isEpisode || ctl.canZap {
                roundButton("forward.end.fill", s.nextEpisode, enabled: ctl.nextItem != nil) { ctl.goNext() }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func roundButton(_ icon: String, _ label: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 24, weight: .semibold)).foregroundColor(.white)
                .frame(width: 56, height: 56).background(Circle().fill(Color.white.opacity(0.14)))
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }

    private var bottomBar: some View {
        VStack(spacing: 6) {
            if ctl.item.kind == .live { LiveGuide(item: ctl.item, t: t) }
            if !ctl.isLive {
                SeekBar(position: ctl.scrubbing ?? ctl.position, duration: ctl.duration,
                        onScrub: { t in ctl.scrubbing = t; ctl.poke() },
                        onCommit: { t in ctl.scrubbing = nil; ctl.seek(to: t) })
                    .frame(height: 36)
                    .accessibilityIdentifier("seek-bar")
            }
            HStack(spacing: 18) {
                if ctl.isLive {
                    Label(s.direct, systemImage: "dot.radiowaves.left.and.right").font(.subheadline.bold()).foregroundColor(Brand.lagon)
                    if let p = ctl.previousChannel {
                        Button { ctl.goPreviousChannel() } label: {
                            Label(t.prevChannel, systemImage: "arrow.uturn.backward").font(.subheadline.bold()).lineLimit(1)
                        }
                        .accessibilityIdentifier("prev-channel")
                        .accessibilityHint(p.name)
                    }
                } else {
                    Text("\(TimeText.clock(ctl.scrubbing ?? ctl.position)) / \(TimeText.clock(ctl.duration))")
                        .font(.subheadline.monospacedDigit()).foregroundColor(.white.opacity(0.9))
                        .accessibilityIdentifier("player-time")
                }
                Spacer()
                tracksMenu
                speedMenu
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .foregroundColor(.white)
    }

    private var tracksMenu: some View {
        Menu {
            TrackSections(ctl: ctl, s: s)
        } label: {
            Image(systemName: "captions.bubble").font(.title3).frame(width: 44, height: 44)
        }
        .accessibilityLabel("\(s.audio) / \(s.subtitles)")
        .accessibilityIdentifier("player-tracks")
    }

    private var speedMenu: some View {
        Menu {
            SpeedOptions(ctl: ctl)
        } label: {
            Text(PlayerMenus.speedLabel(ctl.speed)).font(.subheadline.bold()).frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel(s.speed)
    }

    /// Picture format, sleep timer and (VLC) subtitle delay.
    private var optionsMenu: some View {
        Menu {
            Section(t.aspect) {
                ForEach(PlayerController.aspectModes, id: \.self) { m in
                    Button { ctl.setAspect(m) } label: { optionLabel(aspectName(m), ctl.aspect == m) }
                }
            }
            Section(t.sleepTimer) {
                Button { ctl.setSleep(0) } label: { optionLabel(t.sleepOff, ctl.sleepChoice == 0) }
                ForEach([30, 60, 90], id: \.self) { m in
                    Button { ctl.setSleep(m) } label: { optionLabel(t.sleepMinutes(m), ctl.sleepChoice == m) }
                }
                if !ctl.isLive {
                    Button { ctl.setSleep(-1) } label: {
                        optionLabel(ctl.isEpisode ? t.sleepEndEpisode : t.sleepEndMovie, ctl.sleepChoice == -1)
                    }
                }
            }
            if ctl.canSubtitleDelay {
                Section(t.subsDelay + String(format: " : %+.1f s", ctl.subDelay)) {
                    Button { ctl.adjustSubtitleDelay(-0.5) } label: { Label("−0,5 s", systemImage: "minus") }
                    Button { ctl.adjustSubtitleDelay(0.5) } label: { Label("+0,5 s", systemImage: "plus") }
                    if ctl.subDelay != 0 {
                        Button { ctl.adjustSubtitleDelay(-ctl.subDelay) } label: { Text("0 s") }
                    }
                }
            }
        } label: {
            Image(systemName: ctl.sleepChoice != 0 ? "moon.zzz.fill" : "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
        }
        .accessibilityLabel(t.moreOptions)
        .accessibilityIdentifier("player-options")
    }

    private func aspectName(_ m: String) -> String {
        switch m {
        case "fit": return t.aspectFit
        case "fill": return t.aspectFill
        case "zoom": return t.aspectZoom
        default: return m
        }
    }

    private func optionLabel(_ text: String, _ selected: Bool) -> some View { PlayerMenus.option(text, selected) }
}

/// Menu pieces shared by the full-screen player and the inline player of the pages (v1.5).
enum PlayerMenus {
    static func speedLabel(_ v: Double) -> String { v == 1 ? "1×" : String(format: "%g×", v) }

    @ViewBuilder static func option(_ text: String, _ selected: Bool) -> some View {
        if selected { Label(text, systemImage: "checkmark") } else { Text(text) }
    }
}

/// Audio track and subtitles: two sections of a menu.
struct TrackSections: View {
    @ObservedObject var ctl: PlayerController
    let s: Strings

    var body: some View {
        Section(s.audio) {
            if ctl.audioOptions.isEmpty { Text(s.noTracks) }
            ForEach(ctl.audioOptions) { o in
                Button { ctl.selectAudio(o.id) } label: { PlayerMenus.option(o.name, o.selected) }
            }
        }
        Section(s.subtitles) {
            Button { ctl.selectSubtitle(nil) } label: { PlayerMenus.option(s.disabled, !ctl.subtitleOptions.contains { $0.selected }) }
            ForEach(ctl.subtitleOptions) { o in
                Button { ctl.selectSubtitle(o.id) } label: { PlayerMenus.option(o.name, o.selected) }
            }
        }
    }
}

/// Playback speed choices.
struct SpeedOptions: View {
    @ObservedObject var ctl: PlayerController

    var body: some View {
        ForEach([1.0, 1.25, 1.5, 1.75, 2.0], id: \.self) { sp in
            Button { ctl.setSpeed(sp) } label: { PlayerMenus.option(PlayerMenus.speedLabel(sp), abs(sp - ctl.speed) < 0.01) }
        }
    }
}

/// Hosts the engine's video view (replaced when the controller switches engine), placed by the picture format.
/// v1.5: `active` false = leave the view where it is (the inline player's view is in the full-screen player, or
/// the full-screen player is closing back to the page): only one container may hold it.
struct EngineHost: UIViewRepresentable {
    let view: UIView
    let generation: Int
    var aspect = "fit"
    var videoSize: CGSize = .zero
    var active = true

    func makeUIView(context: Context) -> VideoContainer {
        let container = VideoContainer()
        if active { container.attach(view) }
        container.aspect = aspect
        container.videoSize = videoSize
        return container
    }

    func updateUIView(_ container: VideoContainer, context: Context) {
        if active { container.attach(view) }
        container.aspect = aspect
        container.videoSize = videoSize
    }
}

/// Brightness or volume, while the finger slides.
struct GaugeView: View {
    let gauge: Gauge

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: gauge.kind == .brightness ? "sun.max.fill" : (gauge.value < 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill"))
                .font(.title3).foregroundColor(.white)
            ZStack(alignment: .bottom) {
                Capsule().fill(Color.white.opacity(0.25))
                Capsule().fill(Brand.lagon).frame(height: max(140 * gauge.value, 6))
            }
            .frame(width: 8, height: 140)
            Text("\(Int((gauge.value * 100).rounded())) %").font(.caption.monospacedDigit().bold()).foregroundColor(.white)
        }
        .padding(.vertical, 14).padding(.horizontal, 12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.black.opacity(0.55)))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("gauge")
    }
}

/// Live channel: the programme on now (with its progress) and the next one, from the guide.
struct LiveGuide: View {
    let item: MediaItem
    let t: Tx
    @ObservedObject private var epg = EPGStore.shared

    var body: some View {
        let nn = epg.nowNext(item.id)
        if nn.now != nil || nn.next != nil {
            VStack(alignment: .leading, spacing: 4) {
                if let now = nn.now {
                    Text(t.epgNow(now.title, EPGStore.clock(now.start), EPGStore.clock(now.end)))
                        .font(.subheadline.bold()).lineLimit(1)
                    GeometryReader { g in
                        let total = max(now.end.timeIntervalSince(now.start), 1)
                        let f = min(max(Date().timeIntervalSince(now.start) / total, 0), 1)
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.25))
                            Capsule().fill(Brand.lagon).frame(width: g.size.width * f)
                        }
                    }
                    .frame(height: 4)
                }
                if let next = nn.next {
                    Text(t.epgNext(next.title) + " · " + EPGStore.clock(next.start))
                        .font(.caption).foregroundColor(.white.opacity(0.75)).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("live-guide")
        }
    }
}

/// Locked player: every touch is ignored except a long press on the padlock; a touch shows how to unlock.
struct LockOverlay: View {
    let hint: String
    let unlock: () -> Void
    @State private var showHint = true
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.001).contentShape(Rectangle())
                .onTapGesture { flash() }
            VStack(spacing: 10) {
                Image(systemName: "lock.fill").font(.system(size: 26, weight: .semibold)).foregroundColor(.white)
                    .frame(width: 60, height: 60).background(Circle().fill(Color.black.opacity(0.55)))
                    .onLongPressGesture(minimumDuration: 0.8) { unlock() }
                    .onTapGesture { flash() }
                    .accessibilityElement()
                    .accessibilityIdentifier("unlock")
                    .accessibilityLabel(hint)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { unlock() }
                if showHint {
                    Text(hint).font(.subheadline.bold()).foregroundColor(.white)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Capsule().fill(Color.black.opacity(0.6)))
                        .transition(.opacity)
                }
            }
            .padding(.top, 30)
        }
        .ignoresSafeArea()
        .onAppear { flash() }
    }

    private func flash() {
        withAnimation { showHint = true }
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if !Task.isCancelled { withAnimation { showHint = false } }
        }
    }
}

/// AirPlay button.
struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .white
        v.activeTintColor = UIColor(red: 0x1F / 255, green: 0xC8 / 255, blue: 0xA9 / 255, alpha: 1)
        v.prioritizesVideoDevices = true
        return v
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

/// Progress bar for the finger: tap anywhere to jump there, or drag; the video jumps when the finger lifts.
struct SeekBar: View {
    let position: Double
    let duration: Double
    let onScrub: (Double) -> Void
    let onCommit: (Double) -> Void
    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1)
            let frac = duration > 0 ? min(max(position / duration, 0), 1) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.25)).frame(height: dragging ? 8 : 5)
                Capsule().fill(Brand.lagon).frame(width: w * frac, height: dragging ? 8 : 5)
                Circle().fill(Color.white).frame(width: dragging ? 22 : 16, height: dragging ? 22 : 16)
                    .offset(x: w * frac - (dragging ? 11 : 8))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    dragging = true
                    onScrub(time(at: g.location.x, width: w))
                }
                .onEnded { g in
                    dragging = false
                    onCommit(time(at: g.location.x, width: w))
                })
        }
        .environment(\.layoutDirection, .leftToRight)
        // v1.5: one element for the UI tests (touch at a fraction of its width), with the position as its value.
        .accessibilityElement(children: .ignore)
        .accessibilityValue("\(TimeText.clock(position)) / \(TimeText.clock(duration))")
    }

    private func time(at x: CGFloat, width: CGFloat) -> Double {
        guard duration > 0 else { return 0 }
        return Double(min(max(x / width, 0), 1)) * duration
    }
}

struct PillButtonStyle: ButtonStyle {
    var filled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .foregroundColor(filled ? Brand.ink : .white)
            .background(Capsule().fill(filled ? Brand.lagon : Color.white.opacity(0.16)))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// Screen orientation lock (iPhone: landscape while a video plays).
enum Orientation {
    static func lock(_ mask: UIInterfaceOrientationMask, rotateTo: UIInterfaceOrientationMask) {
        AppDelegate.orientationLock = mask
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        for w in scene.windows { w.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: rotateTo)) { _ in }
    }
}
