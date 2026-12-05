import AVFoundation
import MediaPlayer
import SwiftUI
import UIKit

/// The touch layer above the video (v1.3), in UIKit to make the gestures work together:
/// - short touch: shows or hides the controls; double touch: −10 s / play-pause / +10 s (as before);
/// - finger held on the right half: x2 while it stays; on the left half: rewind x2 (films and episodes);
/// - vertical slide on the right half: brightness; on the left half: volume;
/// - horizontal slide on a live channel: next / previous channel of the list;
/// - pinch: fill the screen / fit.
/// No gesture starts on the edges of the screen (they belong to iOS: control centre, home bar, back).
struct GestureLayer: UIViewRepresentable {
    let ctl: PlayerController
    let locked: Bool

    func makeUIView(context: Context) -> GestureView {
        let v = GestureView()
        v.ctl = ctl
        return v
    }

    func updateUIView(_ v: GestureView, context: Context) {
        v.ctl = ctl
        v.setLocked(locked)
    }
}

final class GestureView: UIView, UIGestureRecognizerDelegate {
    weak var ctl: PlayerController?

    static let sideEdge: CGFloat = 28
    static let topEdge: CGFloat = 44
    static let bottomEdge: CGFloat = 34

    private let volumeView = MPVolumeView(frame: CGRect(x: -2000, y: -2000, width: 10, height: 10))
    private var recognizers: [UIGestureRecognizer] = []
    // The slide in progress.
    private enum Slide { case none, brightness, volume, zap }
    private var slide = Slide.none
    private var slideStart: CGFloat = 0
    private var slideValue: CGFloat = 0
    private var holdSide = 0   // 1 right (x2), -1 left (rewind)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isMultipleTouchEnabled = true
        isAccessibilityElement = true
        accessibilityIdentifier = "player-gestures"
        accessibilityTraits = .allowsDirectInteraction
        volumeView.alpha = 0.01
        volumeView.isUserInteractionEnabled = false
        addSubview(volumeView)

        let double = UITapGestureRecognizer(target: self, action: #selector(onDoubleTap(_:)))
        double.numberOfTapsRequired = 2
        let single = UITapGestureRecognizer(target: self, action: #selector(onTap(_:)))
        single.require(toFail: double)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(onHold(_:)))
        hold.minimumPressDuration = 0.45
        hold.allowableMovement = 14
        let pan = UIPanGestureRecognizer(target: self, action: #selector(onPan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.require(toFail: hold)
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(onPinch(_:)))
        recognizers = [double, single, hold, pan, pinch]
        for r in recognizers {
            r.delegate = self
            addGestureRecognizer(r)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setLocked(_ locked: Bool) {
        for r in recognizers { r.isEnabled = !locked }
        if locked { finishHold(); slide = .none }
    }

    // MARK: edges

    /// True when the point is in the band of an edge, where no gesture starts.
    static func onEdge(_ p: CGPoint, in size: CGSize) -> Bool {
        p.x < sideEdge || p.x > size.width - sideEdge || p.y < topEdge || p.y > size.height - bottomEdge
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if g is UIPinchGestureRecognizer { return true }
        return !Self.onEdge(touch.location(in: self), in: bounds.size)
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        false
    }

    private func side(_ p: CGPoint) -> Int { p.x >= bounds.width / 2 ? 1 : -1 }

    // MARK: touches

    @objc private func onTap(_ g: UITapGestureRecognizer) {
        ctl?.toggleControls()
    }

    @objc private func onDoubleTap(_ g: UITapGestureRecognizer) {
        guard let ctl, bounds.width > 0 else { return }
        let f = g.location(in: self).x / bounds.width
        ctl.logGesture("Double toucher " + (ctl.isLive || (f > 0.35 && f < 0.65) ? "au centre : lecture / pause" : (f <= 0.35 ? "à gauche : −10 s" : "à droite : +10 s")))
        ctl.doubleTap(at: f)
    }

    @objc private func onHold(_ g: UILongPressGestureRecognizer) {
        guard let ctl else { return }
        switch g.state {
        case .began:
            guard ctl.canSpeedGestures else {
                ctl.logGesture("Doigt maintenu : sans effet en direct")
                return
            }
            holdSide = side(g.location(in: self))
            if holdSide > 0 { ctl.beginBoost() } else { ctl.beginRewind() }
        case .ended, .cancelled, .failed:
            finishHold()
        default:
            break
        }
    }

    private func finishHold() {
        guard let ctl else { holdSide = 0; return }
        if holdSide > 0 { ctl.endBoost() } else if holdSide < 0 { ctl.endRewind() }
        holdSide = 0
    }

    @objc private func onPan(_ g: UIPanGestureRecognizer) {
        guard let ctl else { return }
        let t = g.translation(in: self)
        switch g.state {
        case .began:
            let start = g.location(in: self)
            // Direction: the movement so far, plus the speed (the translation can still be zero when the pan
            // begins, which made a vertical slide count as horizontal).
            let v = g.velocity(in: self)
            if abs(t.y) + abs(v.y) * 0.05 > abs(t.x) + abs(v.x) * 0.05 {
                if side(start) > 0 {
                    slide = .brightness
                    slideStart = UIScreen.main.brightness
                    ctl.rememberBrightness(slideStart)
                } else {
                    slide = .volume
                    slideStart = CGFloat(AVAudioSession.sharedInstance().outputVolume)
                }
                slideValue = slideStart
                ctl.showGauge(slide == .brightness ? .brightness : .volume, Double(slideValue))
            } else {
                slide = ctl.item.kind == .live ? .zap : .none
            }
        case .changed:
            guard slide == .brightness || slide == .volume else { return }
            let h = max(bounds.height * 0.8, 1)
            slideValue = min(max(slideStart - t.y / h, 0), 1)
            if slide == .brightness {
                UIScreen.main.brightness = slideValue
                ctl.showGauge(.brightness, Double(slideValue))
            } else {
                setVolume(Float(slideValue))
                ctl.showGauge(.volume, Double(slideValue))
            }
        case .ended, .cancelled, .failed:
            switch slide {
            case .brightness:
                ctl.logGesture("Glisser vertical à droite : luminosité \(pct(slideStart)) → \(pct(slideValue))")
                ctl.hideGaugeSoon()
            case .volume:
                ctl.logGesture("Glisser vertical à gauche : volume \(pct(slideStart)) → \(pct(slideValue))")
                ctl.hideGaugeSoon()
            case .zap:
                if g.state == .ended && abs(t.x) > 70 { ctl.zap(t.x < 0 ? 1 : -1) }
            case .none:
                ctl.logGesture("Glisser horizontal : sans effet hors direct (\(Int(t.x)), \(Int(t.y)) pt)")
            }
            slide = .none
        default:
            break
        }
    }

    @objc private func onPinch(_ g: UIPinchGestureRecognizer) {
        guard g.state == .ended, let ctl else { return }
        if g.scale > 1.15 { ctl.pinch(out: true) } else if g.scale < 0.87 { ctl.pinch(out: false) }
        else { ctl.logGesture(String(format: "Pincer trop léger (x%.2f) : sans effet", g.scale)) }
    }

    // MARK: volume

    private func pct(_ v: CGFloat) -> String { "\(Int((v * 100).rounded())) %" }

    /// iOS has no public call to set the volume: the slider of a hidden MPVolumeView is moved.
    private func setVolume(_ v: Float) {
        guard let slider = volumeView.subviews.compactMap({ $0 as? UISlider }).first else { return }
        slider.value = v
        slider.sendActions(for: .valueChanged)
    }
}

/// The video, placed according to the picture format: fit (whole picture), fill (screen filled, edges cut),
/// zoom (fit ×1.33), or a forced 16:9 / 4:3.
final class VideoContainer: UIView {
    var aspect = "fit" { didSet { if aspect != oldValue { setNeedsLayout() } } }
    var videoSize: CGSize = .zero { didSet { if videoSize != oldValue { setNeedsLayout() } } }
    private(set) var content: UIView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func attach(_ v: UIView) {
        guard v.superview !== self else { return }
        subviews.forEach { $0.removeFromSuperview() }
        v.translatesAutoresizingMaskIntoConstraints = true
        v.autoresizingMask = []
        addSubview(v)
        content = v
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        content?.frame = Self.frame(for: aspect, video: videoSize, in: bounds)
    }

    /// The frame of the video view for a format. Pure: tested.
    static func frame(for aspect: String, video: CGSize, in box: CGRect) -> CGRect {
        func fitted(_ ratio: CGFloat, scale: CGFloat = 1, fill: Bool = false) -> CGRect {
            guard ratio > 0, box.width > 0, box.height > 0 else { return box }
            let boxRatio = box.width / box.height
            var w: CGFloat, h: CGFloat
            if (ratio > boxRatio) != fill { w = box.width; h = w / ratio } else { h = box.height; w = h * ratio }
            w *= scale; h *= scale
            return CGRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h)
        }
        let natural = video.width > 0 && video.height > 0 ? video.width / video.height : 0
        switch aspect {
        case "fill": return natural > 0 ? fitted(natural, fill: true) : box
        case "zoom": return natural > 0 ? fitted(natural, scale: 1.33) : box.insetBy(dx: -box.width * 0.165, dy: -box.height * 0.165)
        case "16:9": return fitted(16.0 / 9.0)
        case "4:3": return fitted(4.0 / 3.0)
        default: return box
        }
    }
}
