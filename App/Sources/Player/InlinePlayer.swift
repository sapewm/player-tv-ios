import SwiftUI
import UIKit

/// v1.5: the player inside a film or episode page, started by ▶ (never by itself: one stream on the account).
/// - one touch on the video: shows or hides the controls (⏯, ±10 s, progress bar, audio / subtitles / speed,
///   full screen, stop);
/// - double touch: full screen (the same controller: same stream, position and pause state); closing the full
///   screen comes back here at the new position.
/// The controller is AppModel.inline; the page stops it when it goes away (unless it is the full screen that
/// covers the page).
struct InlinePlayerView: View {
    @ObservedObject var ctl: PlayerController
    /// The room of the page: the 16:9 box takes the whole width, at most 820 pt and half the height.
    var room: CGSize = CGSize(width: 390, height: 844)
    @EnvironmentObject private var model: AppModel

    private var s: Strings { model.s }
    private var t: Tx { model.t }

    var body: some View {
        ZStack {
            Color.black
            if ctl.fullscreen {
                // The video view is in the full-screen player: only one container may hold it.
                Label(t.inlineInFullscreen, systemImage: "arrow.up.left.and.arrow.down.right")
                    .font(.subheadline.bold()).foregroundColor(.white.opacity(0.8))
            } else {
                EngineHost(view: ctl.engine.videoView, generation: ctl.engineGeneration, aspect: ctl.aspect, videoSize: ctl.videoSize)
                InlineTapLayer(label: t.inlineVideo, hint: t.inlineHint,
                               onSingle: { ctl.inlineTap() },
                               onDouble: {
                                   AppLog.i("Geste", "Double toucher sur la vidéo intégrée : plein écran")
                                   model.showFullscreen(ctl)
                               })
                if ctl.buffering && !ctl.failed {
                    VStack(spacing: 8) {
                        ProgressView().progressViewStyle(.circular).tint(.white).scaleEffect(1.2)
                        if ctl.reconnecting {
                            Text(t.reconnecting(ctl.reconnectAttempt, PlayerController.maxReconnects))
                                .font(.caption.bold()).foregroundColor(.white)
                        }
                    }
                    .allowsHitTesting(false)
                }
                if ctl.failed {
                    failure
                } else if ctl.controlsVisible {
                    controls.transition(.opacity)
                }
            }
        }
        .frame(width: box.width, height: box.height)
        .frame(maxWidth: .infinity)
        .background(Color.black)
        .clipped()
        .environment(\.layoutDirection, .leftToRight)
        .animation(.easeInOut(duration: 0.2), value: ctl.controlsVisible)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inline-player")
        .onChange(of: ctl.shouldClose) { close in if close { model.stopInline("minuterie") } }
    }

    /// 16:9, as wide as the page allows (no black bands above and below the box).
    private var box: CGSize {
        let w = max(min(room.width, 820, room.height * 0.5 * 16 / 9), 160)
        return CGSize(width: w, height: (w * 9 / 16).rounded())
    }

    // MARK: pieces

    private var failure: some View {
        VStack(spacing: 10) {
            Text(s.playbackError).font(.subheadline.bold()).foregroundColor(.white)
            HStack(spacing: 10) {
                Button(s.retry) { ctl.retry() }.buttonStyle(PillButtonStyle(filled: true))
                Button(t.inlineStop) { model.stopInline("bouton après une erreur") }.buttonStyle(PillButtonStyle(filled: false))
            }
        }
        .padding(12)
    }

    private var controls: some View {
        ZStack {
            LinearGradient(colors: [.black.opacity(0.55), .clear, .clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text(ctl.item.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        .accessibilityIdentifier("inline-title")
                    Spacer(minLength: 0)
                    Button { model.stopInline("bouton ✕") } label: {
                        Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 40, height: 40)
                    }
                    .accessibilityLabel(t.inlineStop)
                    .accessibilityIdentifier("inline-close")
                }
                .padding(.leading, 12)
                Spacer(minLength: 0)
                center
                Spacer(minLength: 0)
                bottom
            }
            .foregroundColor(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
    }

    private var center: some View {
        HStack(spacing: 22) {
            if ctl.isEpisode {
                small("backward.end.fill", s.prevEpisode, "inline-prev", enabled: ctl.previousItem != nil) { ctl.goPrevious() }
            }
            if !ctl.isLive { small("gobackward.10", s.live10Back, "inline-back10") { ctl.jump(-10) } }
            Button { ctl.togglePlay() } label: {
                Image(systemName: ctl.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 24, weight: .bold))
                    .foregroundColor(Brand.ink).frame(width: 54, height: 54).background(Circle().fill(Brand.lagon))
            }
            .accessibilityLabel(ctl.isPlaying ? s.pause : s.play)
            .accessibilityIdentifier("inline-playpause")
            if !ctl.isLive { small("goforward.10", s.live10Fwd, "inline-fwd10") { ctl.jump(10) } }
            if ctl.isEpisode {
                small("forward.end.fill", s.nextEpisode, "inline-next", enabled: ctl.nextItem != nil) { ctl.goNext() }
            }
        }
    }

    private func small(_ icon: String, _ label: String, _ id: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundColor(.white)
                .frame(width: 42, height: 42).background(Circle().fill(Color.white.opacity(0.16)))
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private var bottom: some View {
        VStack(spacing: 0) {
            if !ctl.isLive {
                SeekBar(position: ctl.scrubbing ?? ctl.position, duration: ctl.duration,
                        onScrub: { v in ctl.scrubbing = v; ctl.poke() },
                        onCommit: { v in ctl.scrubbing = nil; ctl.seek(to: v) })
                    .frame(height: 26)
                    .padding(.horizontal, 8)
                    .accessibilityIdentifier("inline-seek")
            }
            HStack(spacing: 4) {
                if !ctl.isLive {
                    Text("\(TimeText.clock(ctl.scrubbing ?? ctl.position)) / \(TimeText.clock(ctl.duration))")
                        .font(.caption.monospacedDigit()).foregroundColor(.white.opacity(0.9))
                        .accessibilityIdentifier("inline-time")
                        .padding(.leading, 8)
                }
                Spacer(minLength: 0)
                Menu {
                    TrackSections(ctl: ctl, s: s)
                    Section(s.speed) { SpeedOptions(ctl: ctl) }
                } label: {
                    Image(systemName: "captions.bubble").font(.body).frame(width: 40, height: 36)
                }
                .accessibilityLabel(t.inlineOptions)
                .accessibilityIdentifier("inline-options")
                Button { model.showFullscreen(ctl) } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").font(.body).frame(width: 40, height: 36)
                }
                .accessibilityLabel(t.inlineFullscreen)
                .accessibilityIdentifier("inline-fullscreen")
            }
        }
    }
}

/// The touch layer of the inline video: one touch (controls) or two (full screen). The single touch waits for
/// the double one to fail, so a double touch never also shows or hides the controls.
struct InlineTapLayer: UIViewRepresentable {
    let label: String
    let hint: String
    let onSingle: () -> Void
    let onDouble: () -> Void

    func makeUIView(context: Context) -> InlineTapView {
        let v = InlineTapView()
        update(v)
        return v
    }

    func updateUIView(_ v: InlineTapView, context: Context) { update(v) }

    private func update(_ v: InlineTapView) {
        v.onSingle = onSingle
        v.onDouble = onDouble
        v.accessibilityLabel = label
        v.accessibilityHint = hint
    }
}

final class InlineTapView: UIView {
    var onSingle: () -> Void = {}
    var onDouble: () -> Void = {}

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isAccessibilityElement = true
        accessibilityIdentifier = "inline-video"
        accessibilityTraits = .allowsDirectInteraction
        let double = UITapGestureRecognizer(target: self, action: #selector(doubleTap))
        double.numberOfTapsRequired = 2
        let single = UITapGestureRecognizer(target: self, action: #selector(singleTap))
        single.require(toFail: double)
        addGestureRecognizer(double)
        addGestureRecognizer(single)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func singleTap() { onSingle() }
    @objc private func doubleTap() { onDouble() }
}

/// Screenshot runs only (-PTInline YES on the movie / seriesdetail screens, then -PTInlineDemo): puts the inline
/// player in a state a finger would give. Steps (the first 3 s after ▶, then 5 s apart): pause, play, seek:<s>,
/// full, back, hide.
enum InlineDemo {
    @MainActor
    static func run(_ model: AppModel) {
        guard let demo = UserDefaults.standard.string(forKey: "PTInlineDemo") else { return }
        AppLog.i("Intégré", "Démo des captures : \(demo)")
        Task { @MainActor in
            for (n, step) in demo.split(separator: ",").map(String.init).enumerated() {
                try? await Task.sleep(nanoseconds: n == 0 ? 3_000_000_000 : 5_000_000_000)
                guard let ctl = model.inline else { return }
                switch step {
                case "pause": if ctl.isPlaying { ctl.togglePlay() }
                case "play": if !ctl.isPlaying { ctl.togglePlay() }
                case "full": model.showFullscreen(ctl)
                case "back": model.leaveFullscreen()
                case "hide": ctl.controlsVisible = false
                default:
                    if step.hasPrefix("seek:"), let v = Double(step.dropFirst(5)) { ctl.seek(to: v) }
                }
            }
        }
    }
}
