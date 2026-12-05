import AVFoundation
import AVKit
import UIKit
#if canImport(MobileVLCKit)
import MobileVLCKit
#endif

struct TrackOption: Identifiable, Hashable {
    let id: String
    let name: String
    let selected: Bool
}

/// One way of playing a video. AVPlayer reads HLS (.m3u8) and MP4 with AirPlay and picture in picture;
/// VLCKit reads what AVPlayer refuses (raw MPEG-TS live streams, MKV, AVI…).
protocol PlaybackEngine: AnyObject {
    var name: String { get }
    var videoView: UIView { get }
    var isPlaying: Bool { get }
    var isBuffering: Bool { get }
    var hasFailed: Bool { get }
    var position: Double { get }
    var duration: Double { get }
    var pipController: AVPictureInPictureController? { get }
    func start(url: URL)
    func play()
    func pause()
    func seek(to seconds: Double)
    func setRate(_ rate: Float)
    func stop()
    func audioTracks() -> [TrackOption]
    func subtitleTracks() -> [TrackOption]
    func selectAudio(_ id: String)
    func selectSubtitle(_ id: String?)
    func applyLanguagePreferences(audio: String, subtitles: String)
    /// For the log, when the video closes: measured bitrate, stalls, lost frames (nil if the engine can't tell).
    var statsSummary: String? { get }
    /// Natural size of the picture (zero while unknown).
    var videoSize: CGSize { get }
    /// "16:9", "4:3"… draws the picture with that shape in the whole view; nil = the video's own shape.
    func setForcedAspect(_ ratio: String?)
    /// Subtitles look from Réglages: size 0…3, background 0 none / 1 shadow / 2 opaque.
    func applySubtitleStyle(size: Int, background: Int)
    var supportsSubtitleDelay: Bool { get }
    func setSubtitleDelay(_ seconds: Double)
}

extension PlaybackEngine {
    var statsSummary: String? { nil }
    var supportsSubtitleDelay: Bool { false }
    func setSubtitleDelay(_ seconds: Double) {}
}

enum Engines {
    static var vlcAvailable: Bool {
        #if canImport(MobileVLCKit)
        return true
        #else
        return false
        #endif
    }

    static var vlcVersion: String? {
        #if canImport(MobileVLCKit)
        return VLCLibrary.shared().version
        #else
        return nil
        #endif
    }

    /// Containers AVPlayer reads natively; anything else goes to VLC first.
    static let nativeExtensions: Set<String> = ["m3u8", "mp4", "m4v", "mov", "mp3", "m4a", "aac"]

    static func prefersVLC(_ ext: String) -> Bool { vlcAvailable && !nativeExtensions.contains(ext.lowercased()) }

    static func make(vlc: Bool, subtitles: (Int, Int) = (1, 1)) -> PlaybackEngine {
        #if canImport(MobileVLCKit)
        if vlc { return VLCEngine(options: vlcOptions(size: subtitles.0, background: subtitles.1)) }
        #endif
        return AVEngine()
    }

    /// libVLC options for the subtitles look (freetype text renderer): relative size (the larger the number,
    /// the smaller the text), background box, shadow.
    static func vlcOptions(size: Int, background: Int) -> [String] {
        let rel = [20, 16, 12, 9][min(max(size, 0), 3)]
        var o = ["--freetype-rel-fontsize=\(rel)"]
        switch background {
        case 2: o += ["--freetype-background-opacity=255", "--freetype-shadow-opacity=0"]
        case 1: o += ["--freetype-background-opacity=0", "--freetype-shadow-opacity=200"]
        default: o += ["--freetype-background-opacity=0", "--freetype-shadow-opacity=0"]
        }
        return o
    }
}

final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

// MARK: - AVPlayer

final class AVEngine: NSObject, PlaybackEngine {
    let player = AVPlayer()
    private let view = PlayerLayerView()
    private var statusObservation: NSKeyValueObservation?
    private(set) var hasFailed = false
    private(set) var pipController: AVPictureInPictureController?
    private var audioGroup: AVMediaSelectionGroup?
    private var textGroup: AVMediaSelectionGroup?
    private var pendingLanguages: (String, String)?
    private var failObserver: NSObjectProtocol?

    var name: String { "AVPlayer" }
    var videoView: UIView { view }

    override init() {
        super.init()
        view.backgroundColor = .black
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        player.allowsExternalPlayback = true
        if AVPictureInPictureController.isPictureInPictureSupported() {
            pipController = AVPictureInPictureController(playerLayer: view.playerLayer)
            pipController?.canStartPictureInPictureAutomaticallyFromInline = true
        }
    }

    func start(url: URL) {
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": Net.userAgent]])
        let item = AVPlayerItem(asset: asset)
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] it, _ in
            guard let self else { return }
            if it.status == .failed {
                self.hasFailed = true
                if let e = it.error { AppLog.w("Lecteur", "AVPlayer : échec (\(AppLog.describe(e)))") }
                if let ev = it.errorLog()?.events.last {
                    AppLog.w("Lecteur", "AVPlayer : dernier incident du flux : \(ev.errorDomain) \(ev.errorStatusCode)")
                }
            } else if it.status == .readyToPlay {
                Task { await self.loadGroups(asset) }
            }
        }
        if let old = failObserver { NotificationCenter.default.removeObserver(old) }
        failObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { n in
            let err = n.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            AppLog.w("Lecteur", "AVPlayer : flux coupé pendant la lecture (\(err.map(AppLog.describe) ?? "sans détail"))")
        }
        player.replaceCurrentItem(with: item)
        player.play()
    }

    var statsSummary: String? {
        guard let ev = player.currentItem?.accessLog()?.events.last else { return nil }
        var parts: [String] = []
        if ev.observedBitrate > 0 { parts.append(String(format: "débit mesuré %.1f Mb/s", ev.observedBitrate / 1_000_000)) }
        if ev.indicatedBitrate > 0 { parts.append(String(format: "débit du flux %.1f Mb/s", ev.indicatedBitrate / 1_000_000)) }
        if ev.numberOfStalls > 0 { parts.append("\(ev.numberOfStalls) blocage(s) vus par AVPlayer") }
        if ev.numberOfDroppedVideoFrames > 0 { parts.append("\(ev.numberOfDroppedVideoFrames) image(s) perdue(s)") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private func loadGroups(_ asset: AVURLAsset) async {
        let a = try? await asset.loadMediaSelectionGroup(for: .audible)
        let t = try? await asset.loadMediaSelectionGroup(for: .legible)
        await MainActor.run {
            self.audioGroup = a
            self.textGroup = t
            if let p = self.pendingLanguages { self.applyLanguagePreferences(audio: p.0, subtitles: p.1) }
        }
    }

    var videoSize: CGSize { player.currentItem?.presentationSize ?? .zero }

    func setForcedAspect(_ ratio: String?) {
        view.playerLayer.videoGravity = ratio == nil ? .resizeAspect : .resize
    }

    func applySubtitleStyle(size: Int, background: Int) {
        var attrs: [String: Any] = [kCMTextMarkupAttribute_RelativeFontSize as String: [75, 100, 130, 165][min(max(size, 0), 3)]]
        switch background {
        case 2: attrs[kCMTextMarkupAttribute_CharacterBackgroundColorARGB as String] = [1.0, 0.0, 0.0, 0.0]
        case 1: attrs[kCMTextMarkupAttribute_CharacterEdgeStyle as String] = kCMTextMarkupCharacterEdgeStyle_DropShadow as String
        default: attrs[kCMTextMarkupAttribute_CharacterBackgroundColorARGB as String] = [0.0, 0.0, 0.0, 0.0]
        }
        if let rule = AVTextStyleRule(textMarkupAttributes: attrs) { player.currentItem?.textStyleRules = [rule] }
    }

    var isPlaying: Bool { player.timeControlStatus == .playing }
    var isBuffering: Bool { player.timeControlStatus == .waitingToPlayAtSpecifiedRate || player.currentItem?.status == .unknown }
    var position: Double { let t = player.currentTime().seconds; return t.isFinite ? max(t, 0) : 0 }
    var duration: Double {
        guard let d = player.currentItem?.duration.seconds, d.isFinite, d > 0 else { return 0 }
        return d
    }

    func play() { player.play() }
    func pause() { player.pause() }
    func seek(to seconds: Double) {
        player.seek(to: CMTime(seconds: max(seconds, 0), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: CMTime(seconds: 1, preferredTimescale: 600))
    }
    func setRate(_ rate: Float) {
        player.defaultRate = rate
        if isPlaying { player.rate = rate }
    }
    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        statusObservation = nil
        if let old = failObserver { NotificationCenter.default.removeObserver(old); failObserver = nil }
    }

    private func options(_ group: AVMediaSelectionGroup?) -> [TrackOption] {
        guard let group, let item = player.currentItem else { return [] }
        let current = item.currentMediaSelection.selectedMediaOption(in: group)
        return group.options.enumerated().map { i, o in
            TrackOption(id: "\(i)", name: o.displayName, selected: o == current)
        }
    }

    func audioTracks() -> [TrackOption] { options(audioGroup) }
    func subtitleTracks() -> [TrackOption] { options(textGroup) }

    func selectAudio(_ id: String) {
        guard let g = audioGroup, let i = Int(id), g.options.indices.contains(i) else { return }
        player.currentItem?.select(g.options[i], in: g)
    }

    func selectSubtitle(_ id: String?) {
        guard let g = textGroup else { return }
        if let id, let i = Int(id), g.options.indices.contains(i) {
            player.currentItem?.select(g.options[i], in: g)
        } else if g.allowsEmptySelection {
            player.currentItem?.select(nil, in: g)
        }
    }

    func applyLanguagePreferences(audio: String, subtitles: String) {
        guard audioGroup != nil || textGroup != nil else { pendingLanguages = (audio, subtitles); return }
        pendingLanguages = nil
        if !audio.isEmpty, let g = audioGroup,
           let o = g.options.first(where: { ($0.extendedLanguageTag ?? $0.locale?.identifier ?? "").lowercased().hasPrefix(audio) }) {
            player.currentItem?.select(o, in: g)
        }
        if subtitles == "off" {
            selectSubtitle(nil)
        } else if !subtitles.isEmpty, let g = textGroup,
                  let o = g.options.first(where: { ($0.extendedLanguageTag ?? $0.locale?.identifier ?? "").lowercased().hasPrefix(subtitles) }) {
            player.currentItem?.select(o, in: g)
        }
    }
}

// MARK: - VLCKit

#if canImport(MobileVLCKit)
final class VLCEngine: NSObject, PlaybackEngine {
    let player: VLCMediaPlayer
    private let view = UIView()
    private var languages: (String, String)?
    private var languagesApplied = false

    var name: String { "VLC" }
    var videoView: UIView { view }
    var pipController: AVPictureInPictureController? { nil }

    /// One libVLC instance per set of options, created once and kept: creating and destroying a libVLC
    /// instance for every channel would be slow, and a destroyed instance can block the next one.
    private static var libraries: [[String]: VLCLibrary] = [:]

    static func library(_ options: [String]) -> VLCLibrary {
        if let l = libraries[options] { return l }
        let l = VLCLibrary(options: options)
        libraries[options] = l
        return l
    }

    init(options: [String] = []) {
        player = options.isEmpty ? VLCMediaPlayer() : VLCMediaPlayer(library: Self.library(options))
        super.init()
        view.backgroundColor = .black
        player.drawable = view
    }

    var videoSize: CGSize { player.videoSize }

    func setForcedAspect(_ ratio: String?) {
        if let ratio {
            ratio.withCString { player.videoAspectRatio = UnsafeMutablePointer(mutating: $0) }
        } else {
            player.videoAspectRatio = nil
        }
    }

    /// Set when the player is created (libVLC options): nothing to do here.
    func applySubtitleStyle(size: Int, background: Int) {}

    var supportsSubtitleDelay: Bool { true }

    func setSubtitleDelay(_ seconds: Double) { player.currentVideoSubTitleDelay = Int(seconds * 1_000_000) }

    func start(url: URL) {
        let media = VLCMedia(url: url)
        media.addOption(":http-user-agent=\(Net.userAgent)")
        media.addOption(":network-caching=1500")
        player.media = media
        player.play()
    }

    var isPlaying: Bool {
        let playing = player.isPlaying
        if playing, !languagesApplied, let l = languages { languagesApplied = true; applyNow(audio: l.0, subtitles: l.1) }
        return playing
    }
    var isBuffering: Bool { player.state == .buffering || player.state == .opening }
    var hasFailed: Bool { player.state == .error }
    var position: Double { Double(player.time.intValue) / 1000 }
    var duration: Double {
        let ms = player.media?.length.intValue ?? 0
        return ms > 0 ? Double(ms) / 1000 : 0
    }

    func play() { player.play() }
    func pause() { player.pause() }
    func seek(to seconds: Double) { player.time = VLCTime(int: Int32(max(seconds, 0) * 1000)) }
    func setRate(_ rate: Float) { player.rate = rate }
    func stop() { player.stop() }

    private func tracks(names: [Any]?, indexes: [Any]?, current: Int32) -> [TrackOption] {
        let n = (names as? [String]) ?? []
        let ids = (indexes as? [NSNumber]) ?? []
        return zip(n, ids).compactMap { name, idx in
            idx.int32Value < 0 ? nil : TrackOption(id: idx.stringValue, name: name, selected: idx.int32Value == current)
        }
    }

    func audioTracks() -> [TrackOption] {
        tracks(names: player.audioTrackNames, indexes: player.audioTrackIndexes, current: player.currentAudioTrackIndex)
    }

    func subtitleTracks() -> [TrackOption] {
        tracks(names: player.videoSubTitlesNames, indexes: player.videoSubTitlesIndexes, current: player.currentVideoSubTitleIndex)
    }

    func selectAudio(_ id: String) { if let i = Int32(id) { player.currentAudioTrackIndex = i } }
    func selectSubtitle(_ id: String?) { player.currentVideoSubTitleIndex = id.flatMap { Int32($0) } ?? -1 }

    func applyLanguagePreferences(audio: String, subtitles: String) { languages = (audio, subtitles) }

    private func applyNow(audio: String, subtitles: String) {
        if !audio.isEmpty, let t = audioTracks().first(where: { $0.name.lowercased().contains(LanguageNames.name(audio).lowercased()) || $0.name.lowercased().contains("[\(audio)]") }) {
            selectAudio(t.id)
        }
        if subtitles == "off" {
            selectSubtitle(nil)
        } else if !subtitles.isEmpty, let t = subtitleTracks().first(where: { $0.name.lowercased().contains(LanguageNames.name(subtitles).lowercased()) || $0.name.lowercased().contains("[\(subtitles)]") }) {
            selectSubtitle(t.id)
        }
    }
}
#endif

/// Language codes offered in Réglages, with their English names (VLC track names are usually English).
enum LanguageNames {
    static let codes = ["fr", "en", "ar", "es", "de", "it", "pt", "tr"]
    static func name(_ code: String) -> String {
        Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code
    }
    static func display(_ code: String, lang: String) -> String {
        (Locale(identifier: lang).localizedString(forLanguageCode: code) ?? code).capitalized
    }
}
