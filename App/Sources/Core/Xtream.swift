import Foundation

enum NetError: Error, LocalizedError {
    case http(Int)
    case badData
    case badAddress

    var errorDescription: String? {
        switch self {
        case .http(let c): return "HTTP \(c)"
        case .badData: return "données illisibles"
        case .badAddress: return "adresse invalide"
        }
    }
}

/// HTTP access shared by the lists and the player. Many IPTV panels only answer known player user agents.
enum Net {
    static let userAgent = "VLC/3.0.20 LibVLC/3.0.20"

    private static func makeSession() -> URLSession {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 30
        c.timeoutIntervalForResource = 240
        c.httpAdditionalHeaders = ["User-Agent": userAgent]
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: c)
    }

    private(set) static var session = makeSession()

    /// « Redémarrer la connexion »: cancels every request in flight and starts a fresh session.
    static func reset() {
        session.invalidateAndCancel()
        session = makeSession()
    }

    static func data(_ url: URL, progress: ((Double) -> Void)? = nil) async throws -> Data {
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if progress == nil {
            let (d, r) = try await session.data(for: req)
            try check(r)
            return d
        }
        let (bytes, r) = try await session.bytes(for: req)
        try check(r)
        let total = r.expectedContentLength
        var data = Data()
        if total > 0 { data.reserveCapacity(Int(total)) }
        var last = -1
        var buffer = [UInt8]()
        buffer.reserveCapacity(1 << 16)
        for try await b in bytes {
            buffer.append(b)
            if buffer.count >= 1 << 16 {
                data.append(contentsOf: buffer)
                buffer.removeAll(keepingCapacity: true)
                if total > 0 {
                    let pct = Int(Double(data.count) * 100 / Double(total))
                    if pct != last { last = pct; progress?(min(Double(pct), 99)) }
                }
            }
        }
        data.append(contentsOf: buffer)
        progress?(100)
        return data
    }

    private static func check(_ r: URLResponse) throws {
        if let h = r as? HTTPURLResponse, !(200..<300).contains(h.statusCode) { throw NetError.http(h.statusCode) }
    }
}

/// Xtream Codes API: URLs and parsing. Parsing works on raw JSON (JSONSerialization) because panels send
/// numbers, strings or null for the same field.
enum Xtream {
    static func api(_ c: SourceConfig, _ action: String?, _ extra: [URLQueryItem] = []) -> URL? {
        guard var comps = URLComponents(string: c.base + "/player_api.php") else { return nil }
        var q = [URLQueryItem(name: "username", value: c.username), URLQueryItem(name: "password", value: c.password)]
        if let action { q.append(URLQueryItem(name: "action", value: action)) }
        comps.queryItems = q + extra
        return comps.url
    }

    static func streamURL(_ c: SourceConfig, kind: String, id: String, ext: String) -> String {
        "\(c.base)/\(kind)/\(c.username.pathSegmentEncoded)/\(c.password.pathSegmentEncoded)/\(id).\(ext)"
    }

    // MARK: parsing helpers

    static func str(_ v: Any?) -> String {
        switch v {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        default: return ""
        }
    }

    /// A JSON array of objects; some panels send an object keyed "0", "1"… instead.
    static func objects(_ data: Data) throws -> [[String: Any]] {
        let root = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        if let arr = root as? [Any] { return arr.compactMap { $0 as? [String: Any] } }
        if let dict = root as? [String: Any] {
            return dict.keys.sorted { $0.compare($1, options: .numeric) == .orderedAscending }
                .compactMap { dict[$0] as? [String: Any] }
        }
        return []
    }

    static func categories(_ data: Data) -> [Category] {
        guard let list = try? objects(data) else { return [] }
        return list.compactMap { o in
            let id = str(o["category_id"])
            guard !id.isEmpty else { return nil }
            let name = str(o["category_name"])
            return Category(id: id, name: name.isEmpty ? id : name)
        }
    }

    /// Keeps only the categories that hold something (falls back to all of them if none matches).
    static func used(_ cats: [Category], ids: Set<String>) -> [Category] {
        let kept = cats.filter { ids.contains($0.id) }
        return kept.isEmpty ? cats : kept
    }

    static func liveCatalog(_ c: SourceConfig, cats catsData: Data, streams: Data, loadedAt: Date = Date()) throws -> Catalog {
        let cats = categories(catsData)
        let byId = Dictionary(cats.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var items: [MediaItem] = []
        let list = try objects(streams)
        items.reserveCapacity(list.count)
        var seen = Set<String>()
        for o in list {
            let sid = str(o["stream_id"])
            guard !sid.isEmpty, seen.insert(sid).inserted else { continue }
            let cid = str(o["category_id"])
            items.append(MediaItem(id: "xt:\(sid)", name: str(o["name"]),
                                   url: streamURL(c, kind: "live", id: sid, ext: c.xtreamExt),
                                   logo: str(o["stream_icon"]), categoryId: cid, categoryName: byId[cid]?.name ?? "",
                                   kind: .live, added: Int64(str(o["added"])) ?? 0, ext: c.xtreamExt,
                                   epgId: str(o["epg_channel_id"]).trimmingCharacters(in: .whitespaces)))
        }
        return Catalog(categories: used(cats, ids: Set(items.map(\.categoryId))), items: items, loadedAt: loadedAt)
    }

    static func movieCatalog(_ c: SourceConfig, cats catsData: Data, streams: Data, loadedAt: Date = Date()) throws -> Catalog {
        let cats = categories(catsData)
        let byId = Dictionary(cats.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var items: [MediaItem] = []
        let list = try objects(streams)
        items.reserveCapacity(list.count)
        var seen = Set<String>()
        for o in list {
            let sid = str(o["stream_id"])
            guard !sid.isEmpty, seen.insert(sid).inserted else { continue }
            var ext = str(o["container_extension"])
            if ext.isEmpty { ext = "mp4" }
            let cid = str(o["category_id"])
            items.append(MediaItem(id: "mv:\(sid)", name: str(o["name"]),
                                   url: streamURL(c, kind: "movie", id: sid, ext: ext),
                                   logo: str(o["stream_icon"]), categoryId: cid, categoryName: byId[cid]?.name ?? "",
                                   kind: .movie, added: Int64(str(o["added"])) ?? 0, ext: ext))
        }
        return Catalog(categories: used(cats, ids: Set(items.map(\.categoryId))), items: items, loadedAt: loadedAt)
    }

    static func seriesCatalog(cats catsData: Data, series data: Data, loadedAt: Date = Date()) throws -> SeriesCatalog {
        let cats = categories(catsData)
        let byId = Dictionary(cats.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [Series] = []
        let list = try objects(data)
        out.reserveCapacity(list.count)
        var seen = Set<String>()
        for o in list {
            let sid = str(o["series_id"])
            guard !sid.isEmpty, seen.insert(sid).inserted else { continue }
            let cid = str(o["category_id"])
            var mod = str(o["last_modified"])
            if mod.isEmpty { mod = str(o["lastModified"]) }
            out.append(Series(id: sid, name: str(o["name"]), cover: str(o["cover"]), categoryId: cid,
                              categoryName: byId[cid]?.name ?? "", added: Int64(mod) ?? 0))
        }
        return SeriesCatalog(categories: used(cats, ids: Set(out.map(\.categoryId))), series: out, loadedAt: loadedAt)
    }

    /// Episodes of one series (flattened over seasons, natural order) and its synopsis.
    static func seriesInfo(_ c: SourceConfig, _ data: Data) -> (episodes: [Episode], plot: String?) {
        let full = seriesDetails(c, data)
        return (full.episodes, full.plot)
    }

    static func seriesTrailer(_ data: Data) -> String? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return trailer(root["info"] as? [String: Any])
    }

    static func seriesDetails(_ c: SourceConfig, _ data: Data) -> (episodes: [Episode], plot: String?) {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return ([], nil) }
        let info = root["info"] as? [String: Any]
        var plot = str(info?["plot"])
        if plot.isEmpty { plot = str(info?["description"]) }
        var seasons: [(String, [Any])] = []
        if let dict = root["episodes"] as? [String: Any] {
            for (k, v) in dict { if let arr = v as? [Any] { seasons.append((k, arr)) } }
        } else if let arr = root["episodes"] as? [Any] {
            for (i, v) in arr.enumerated() { if let a = v as? [Any] { seasons.append(("\(i + 1)", a)) } }
        }
        var out: [Episode] = []
        for (key, arr) in seasons {
            for case let o as [String: Any] in arr {
                let id = str(o["id"])
                guard !id.isEmpty else { continue }
                let season = Int(key) ?? Int(str(o["season"])) ?? 0
                var ext = str(o["container_extension"])
                if ext.isEmpty { ext = "mp4" }
                let num = str(o["episode_num"])
                var title = str(o["title"])
                if title.isEmpty { title = "S\(season)E\(num)" }
                let epInfo = o["info"] as? [String: Any]
                out.append(Episode(id: id, title: num.isEmpty ? title : "S\(season)E\(num) · \(title)",
                                   url: streamURL(c, kind: "series", id: id, ext: ext), season: season, ext: ext,
                                   image: str(epInfo?["movie_image"]), num: num, rawTitle: title))
            }
        }
        out.sort { a, b in a.season != b.season ? a.season < b.season : NaturalOrder.compare(a.title, b.title) }
        let p = plot.trimmingCharacters(in: .whitespacesAndNewlines)
        return (out, p.isEmpty ? nil : p)
    }

    static func vodPlot(_ data: Data) -> String? { vodInfo(data).plot }

    /// Synopsis and YouTube trailer of a film (get_vod_info).
    static func vodInfo(_ data: Data) -> (plot: String?, trailer: String?) {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let info = root["info"] as? [String: Any] else { return (nil, nil) }
        var plot = str(info["plot"])
        if plot.isEmpty { plot = str(info["description"]) }
        let p = plot.trimmingCharacters(in: .whitespacesAndNewlines)
        return (p.isEmpty ? nil : p, trailer(info))
    }

    /// The youtube_trailer field (an id or a full address), nil when empty.
    static func trailer(_ info: [String: Any]?) -> String? {
        var t = str(info?["youtube_trailer"]).trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { t = str(info?["trailer"]).trimmingCharacters(in: .whitespacesAndNewlines) }
        return t.isEmpty ? nil : t
    }

    /// The YouTube page of a trailer (opened in the YouTube app when installed, else in the browser).
    static func trailerURL(_ value: String) -> URL? {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.lowercased().hasPrefix("http"), let u = URL(string: v) { return u }
        var id = v
        if let r = v.range(of: "v=") { id = String(v[r.upperBound...].prefix { $0 != "&" }) }
        guard !id.isEmpty, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return nil }
        var c = URLComponents()
        c.scheme = "https"
        c.host = "www.youtube.com"
        c.path = "/watch"
        c.queryItems = [URLQueryItem(name: "v", value: id)]
        return c.url
    }

    /// get_short_epg: programmes with titles in base64 (as most panels send them), sorted by start.
    static func shortEPG(_ data: Data) -> [Programme] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let list = root["epg_listings"] as? [Any] else { return [] }
        var out: [Programme] = []
        for case let o as [String: Any] in list {
            let rawTitle = str(o["title"])
            let title = decode64(rawTitle) ?? rawTitle
            var start = Double(str(o["start_timestamp"])) ?? 0
            var end = Double(str(o["stop_timestamp"])) ?? 0
            if start <= 0 { start = epgDate(str(o["start"])) ?? 0 }
            if end <= 0 { end = epgDate(str(o["end"])) ?? epgDate(str(o["stop"])) ?? 0 }
            guard start > 0, end > start, !title.isEmpty else { continue }
            out.append(Programme(title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                 start: Date(timeIntervalSince1970: start), end: Date(timeIntervalSince1970: end)))
        }
        return out.sorted { $0.start < $1.start }
    }

    static func decode64(_ s: String) -> String? {
        guard !s.isEmpty, s.count % 4 == 0, let d = Data(base64Encoded: s), let text = String(data: d, encoding: .utf8) else { return nil }
        return text
    }

    private static let epgFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static func epgDate(_ s: String) -> Double? { epgFormat.date(from: s)?.timeIntervalSince1970 }

    /// Account check for the connection form, and the details for « Mon compte ».
    static func account(_ data: Data) -> (ok: Bool, info: AccountInfo) {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let u = root["user_info"] as? [String: Any] else { return (false, AccountInfo()) }
        var info = AccountInfo()
        info.status = str(u["status"])
        if let t = Double(str(u["exp_date"])), t > 0 { info.expiry = Date(timeIntervalSince1970: t) }
        info.maxConnections = str(u["max_connections"])
        info.activeConnections = str(u["active_cons"])
        let ok = str(u["auth"]) == "1" || info.status.caseInsensitiveCompare("Active") == .orderedSame
        return (ok, info)
    }
}
