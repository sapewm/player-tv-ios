import AVKit
import SwiftUI
import UIKit

/// Full-screen player. A touch on the video shows or hides the controls; every touch on a control keeps
/// them up for 4.5 s. On iPhone the screen turns to landscape while a video is open.
struct PlayerScreen: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var ctl: PlayerController

    init(request: PlayRequest, model: AppModel) {
        _ctl = StateObject(wrappedValue: PlayerController(request: request, model: model))
    }

    private var s: Strings { model.s }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            EngineHost(view: ctl.engine.videoView, generation: ctl.engineGeneration).ignoresSafeArea()
            GeometryReader { g in
                Color.black.opacity(0.001).contentShape(Rectangle())
                    .gesture(SpatialTapGesture(count: 2)
                        .onEnded { v in ctl.doubleTap(at: g.size.width > 0 ? v.location.x / g.size.width : 0.5) }
                        .exclusively(before: TapGesture().onEnded { ctl.toggleControls() }))
            }
            .environment(\.layoutDirection, .leftToRight)
            .ignoresSafeArea()
            if ctl.buffering && !ctl.failed {
                ProgressView().progressViewStyle(.circular).tint(.white).scaleEffect(1.5).allowsHitTesting(false)
            }
            if ctl.failed { failurePanel }
            if ctl.controlsVisible { controls.transition(.opacity) }
            pills
        }
        .animation(.easeInOut(duration: 0.2), value: ctl.controlsVisible)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
        .onAppear {
            ctl.begin()
            if UIDevice.current.userInterfaceIdiom == .phone { Orientation.lock(.landscape, rotateTo: .landscapeRight) }
        }
        .onDisappear {
            ctl.end()
            if UIDevice.current.userInterfaceIdiom == .phone { Orientation.lock(.allButUpsideDown, rotateTo: .portrait) }
        }
    }

    private func close() { model.nowPlaying = nil }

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
            if !ctl.isLive {
                SeekBar(position: ctl.scrubbing ?? ctl.position, duration: ctl.duration,
                        onScrub: { t in ctl.scrubbing = t; ctl.poke() },
                        onCommit: { t in ctl.scrubbing = nil; ctl.seek(to: t) })
                    .frame(height: 36)
            }
            HStack(spacing: 18) {
                if ctl.isLive {
                    Label(s.direct, systemImage: "dot.radiowaves.left.and.right").font(.subheadline.bold()).foregroundColor(Brand.lagon)
                } else {
                    Text("\(TimeText.clock(ctl.scrubbing ?? ctl.position)) / \(TimeText.clock(ctl.duration))")
                        .font(.subheadline.monospacedDigit()).foregroundColor(.white.opacity(0.9))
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
            Section(s.audio) {
                if ctl.audioOptions.isEmpty { Text(s.noTracks) }
                ForEach(ctl.audioOptions) { o in
                    Button { ctl.selectAudio(o.id) } label: { optionLabel(o.name, o.selected) }
                }
            }
            Section(s.subtitles) {
                Button { ctl.selectSubtitle(nil) } label: { optionLabel(s.disabled, !ctl.subtitleOptions.contains { $0.selected }) }
                ForEach(ctl.subtitleOptions) { o in
                    Button { ctl.selectSubtitle(o.id) } label: { optionLabel(o.name, o.selected) }
                }
            }
        } label: {
            Image(systemName: "captions.bubble").font(.title3).frame(width: 44, height: 44)
        }
        .accessibilityLabel("\(s.audio) / \(s.subtitles)")
    }

    private var speedMenu: some View {
        Menu {
            ForEach([1.0, 1.25, 1.5, 1.75, 2.0], id: \.self) { sp in
                Button { ctl.setSpeed(sp) } label: { optionLabel(speedLabel(sp), abs(sp - ctl.speed) < 0.01) }
            }
        } label: {
            Text(speedLabel(ctl.speed)).font(.subheadline.bold()).frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel(s.speed)
    }

    private func speedLabel(_ v: Double) -> String {
        v == 1 ? "1×" : String(format: "%g×", v)
    }

    @ViewBuilder private func optionLabel(_ text: String, _ selected: Bool) -> some View {
        if selected { Label(text, systemImage: "checkmark") } else { Text(text) }
    }
}

/// Hosts the engine's video view (replaced when the controller switches engine).
struct EngineHost: UIViewRepresentable {
    let view: UIView
    let generation: Int

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        attach(view, to: container)
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        if view.superview !== container {
            container.subviews.forEach { $0.removeFromSuperview() }
            attach(view, to: container)
        }
    }

    private func attach(_ v: UIView, to container: UIView) {
        v.translatesAutoresizingMaskIntoConstraints = true
        v.frame = container.bounds
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(v)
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
