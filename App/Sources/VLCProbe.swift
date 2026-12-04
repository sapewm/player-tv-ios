import MobileVLCKit

/// Proves VLCKit is linked into the app (shown in Réglages → À propos later).
enum VLCProbe {
    static var version: String { VLCLibrary.shared().version }
}
