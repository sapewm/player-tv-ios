import Foundation

/// FNV-1a 64-bit: a hash that stays the same from one launch to the next (Swift's hashValue does not),
/// used for playlist item ids and cache folder names.
enum StableHash {
    static func value(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 {
            h ^= UInt64(b)
            h = h &* 0x100000001b3
        }
        return h
    }

    static func hex(_ s: String) -> String { String(value(s), radix: 16) }
}

/// Search folding: lowercase, no accents (é → e), Arabic letter variants unified, so « ete » finds « Été ».
enum Fold {
    static func fold(_ s: String) -> String {
        var out = s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        if out.unicodeScalars.contains(where: { $0.value >= 0x0600 && $0.value <= 0x06FF }) {
            out = out.replacingOccurrences(of: "أ", with: "ا").replacingOccurrences(of: "إ", with: "ا")
                .replacingOccurrences(of: "آ", with: "ا").replacingOccurrences(of: "ة", with: "ه")
                .replacingOccurrences(of: "ى", with: "ي")
        }
        return out
    }
}

/// Natural ordering for episode titles: Latin titles first, then Arabic; digit runs compared as numbers
/// (so « E2 » comes before « E10 »).
enum NaturalOrder {
    static func isArabicFirst(_ s: String) -> Bool {
        guard let c = s.unicodeScalars.first(where: { CharacterSet.alphanumerics.contains($0) }) else { return false }
        let v = c.value
        return (0x0600...0x06FF).contains(v) || (0x0750...0x077F).contains(v) || (0x08A0...0x08FF).contains(v)
            || (0xFB50...0xFDFF).contains(v) || (0xFE70...0xFEFF).contains(v)
    }

    static func compare(_ x: String, _ y: String) -> Bool {
        let gx = isArabicFirst(x) ? 2 : 0, gy = isArabicFirst(y) ? 2 : 0
        if gx != gy { return gx < gy }
        return x.compare(y, options: [.numeric, .caseInsensitive]) == .orderedAscending
    }
}

enum TimeText {
    /// 3725 s -> "1:02:05", 65 s -> "1:05".
    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let t = Int(seconds.rounded(.down))
        let h = t / 3600, m = (t % 3600) / 60, s = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

extension String {
    /// Percent-encodes one path segment (user names and passwords may contain reserved characters).
    var pathSegmentEncoded: String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        return addingPercentEncoding(withAllowedCharacters: allowed) ?? self
    }

    /// Lowercased file extension of a URL string, without query ("…/12.mkv?x=1" -> "mkv").
    var urlExtension: String {
        let noQuery = split(separator: "?", maxSplits: 1).first.map(String.init) ?? self
        guard let last = noQuery.split(separator: "/").last, let dot = last.lastIndex(of: ".") else { return "" }
        return String(last[last.index(after: dot)...]).lowercased()
    }
}

func nowMillis() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
