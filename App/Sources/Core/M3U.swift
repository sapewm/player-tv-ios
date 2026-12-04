import Foundation

/// M3U / M3U8 playlist parser.
///
/// Item ids come from a stable hash of the stream URL. The Android version gave two entries with the same URL
/// the same id, which broke the lists (duplicate keys); here the 2nd, 3rd… copy get « -2 », « -3 »… so every
/// id is unique and still the same from one launch to the next.
enum M3U {
    static func parse(_ text: String, loadedAt: Date = Date()) -> Catalog {
        var items: [MediaItem] = []
        var catOrder: [String] = []
        var catSeen = Set<String>()
        var idCount: [String: Int] = [:]
        var name = "", logo = "", group = ""

        text.enumerateLines { raw, _ in
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { return }
            let upper = line.prefix(7).uppercased()
            if upper.hasPrefix("#EXTINF") {
                name = Self.title(line)
                logo = Self.attr(line, "tvg-logo")
                group = Self.attr(line, "group-title")
                if name.isEmpty { name = Self.attr(line, "tvg-name") }
            } else if upper.hasPrefix("#EXTGRP") {
                if let c = line.firstIndex(of: ":") { group = String(line[line.index(after: c)...]).trimmingCharacters(in: .whitespaces) }
            } else if line.hasPrefix("#") {
                return
            } else {
                let cat = group.isEmpty ? "Autres" : group
                if catSeen.insert(cat).inserted { catOrder.append(cat) }
                let base = "m3u:" + StableHash.hex(line)
                let n = (idCount[base] ?? 0) + 1
                idCount[base] = n
                let id = n == 1 ? base : "\(base)-\(n)"
                let fallback = line.split(separator: "/").last.map(String.init) ?? line
                items.append(MediaItem(id: id, name: name.isEmpty ? fallback : name, url: line, logo: logo,
                                       categoryId: cat, categoryName: cat, kind: .live, ext: line.urlExtension))
                name = ""; logo = ""; group = ""
            }
        }
        return Catalog(categories: catOrder.map { Category(id: $0, name: $0) }, items: items, loadedAt: loadedAt)
    }

    /// Text after the first comma that is outside quotes (titles may follow attributes containing commas).
    static func title(_ line: String) -> String {
        var inQuotes = false
        for i in line.indices {
            let ch = line[i]
            if ch == "\"" { inQuotes.toggle() }
            if ch == "," && !inQuotes {
                return String(line[line.index(after: i)...]).trimmingCharacters(in: .whitespaces)
            }
        }
        return ""
    }

    /// Value of key="value" in an #EXTINF line (case-insensitive key).
    static func attr(_ line: String, _ key: String) -> String {
        guard let r = line.range(of: key + "=\"", options: .caseInsensitive) else { return "" }
        let rest = line[r.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return "" }
        return String(rest[..<end])
    }
}
