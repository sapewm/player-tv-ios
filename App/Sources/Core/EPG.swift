import Foundation

/// Programme guide, read on demand with get_short_epg: the channel being watched, and the rows of the channel list
/// still on screen once the scrolling stopped. Kept 30 min; 20 requests a minute at most; nothing for a channel
/// without epg_channel_id. (The full guide is not downloaded: far too big for a catalogue of 16 000 channels.)
@MainActor
final class EPGStore: ObservableObject {
    static let shared = EPGStore()
    static let perMinute = 20

    @Published private(set) var programmes: [String: [Programme]] = [:]   // item id -> programmes
    private(set) var requestCount = 0
    private var fetchedAt: [String: Date] = [:]
    private var inFlight = Set<String>()
    private var pending: [(item: MediaItem, priority: Bool)] = []
    private var stamps: [Date] = []
    private var visible: [String: MediaItem] = [:]
    private var settle: Task<Void, Never>?
    private var later: Task<Void, Never>?
    private var source: SourceConfig?
    let ttl: TimeInterval

    private init() {
        let t = UserDefaults.standard.double(forKey: "PTEpgTTL")
        ttl = t > 0 ? t : 1800
    }

    func reset(_ src: SourceConfig?) {
        source = src
        programmes = [:]
        fetchedAt = [:]
        pending = []
        visible = [:]
    }

    // MARK: rows of the list

    func appeared(_ item: MediaItem) {
        guard !item.epgId.isEmpty else { return }
        visible[item.id] = item
        settle?.cancel()
        settle = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)   // the list stopped moving
            guard !Task.isCancelled, let self else { return }
            for it in self.visible.values.sorted(by: { $0.id < $1.id }) { self.request(it, priority: false) }
        }
    }

    func disappeared(_ item: MediaItem) { visible[item.id] = nil }

    // MARK: requests

    /// priority: the channel open in the player (asked before the rows of the list).
    func request(_ item: MediaItem, priority: Bool) {
        guard !item.epgId.isEmpty, let src = source, src.type == .xtream else { return }
        if let at = fetchedAt[item.id], Date().timeIntervalSince(at) < ttl { return }
        if inFlight.contains(item.id) { return }
        if let i = pending.firstIndex(where: { $0.item.id == item.id }) {
            if priority { pending.remove(at: i); pending.insert((item, true), at: 0) }
        } else if priority {
            pending.insert((item, true), at: 0)
        } else {
            pending.append((item, false))
        }
        drain()
    }

    private func drain() {
        let now = Date()
        stamps = stamps.filter { now.timeIntervalSince($0) < 60 }
        while !pending.isEmpty && stamps.count < Self.perMinute {
            let next = pending.removeFirst()
            // A row that left the screen while waiting is not asked any more.
            if !next.priority && visible[next.item.id] == nil { continue }
            stamps.append(now)
            inFlight.insert(next.item.id)
            requestCount += 1
            let item = next.item
            Task { await self.fetch(item) }
        }
        if !pending.isEmpty, later == nil, let oldest = stamps.first {
            let wait = max(60 - now.timeIntervalSince(oldest), 0.5)
            AppLog.i("Guide", "Limite de \(Self.perMinute) demandes par minute atteinte : \(pending.count) chaîne(s) attendent \(Int(wait)) s")
            later = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                guard let self else { return }
                self.later = nil
                self.drain()
            }
        }
    }

    private func fetch(_ item: MediaItem) async {
        defer { inFlight.remove(item.id) }
        guard let src = source,
              let url = Xtream.api(src, "get_short_epg", [URLQueryItem(name: "stream_id", value: item.streamId),
                                                         URLQueryItem(name: "limit", value: "4")]) else { return }
        do {
            let data = try await Net.data(url)
            let list = await Task.detached(priority: .utility) { Xtream.shortEPG(data) }.value
            fetchedAt[item.id] = Date()
            programmes[item.id] = list
            AppLog.i("Guide", "« \(item.name) » : \(list.count) programme(s)" + (list.first.map { " — en ce moment « \($0.title) »" } ?? ""))
        } catch {
            fetchedAt[item.id] = Date()   // no new try before the cache delay: the server is spared
            AppLog.w("Guide", "« \(item.name) » : guide illisible (\(AppLog.describe(error)))")
        }
    }

    // MARK: reading

    /// The programme on now and the next one.
    func nowNext(_ id: String, at date: Date = Date()) -> (now: Programme?, next: Programme?) {
        guard let list = programmes[id], !list.isEmpty else { return (nil, nil) }
        if let i = list.firstIndex(where: { $0.start <= date && date < $0.end }) {
            return (list[i], list.indices.contains(i + 1) ? list[i + 1] : nil)
        }
        return (nil, list.first { $0.start > date })
    }

    private static let clockFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    static func clock(_ d: Date) -> String { clockFormat.string(from: d) }
}
