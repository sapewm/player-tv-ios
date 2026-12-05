import CommonCrypto
import CryptoKit
import Foundation
import Security
import UIKit

// v1.4 — remote activation by code (SPEC-RELAY.md). The app shows a device code; the person who manages the
// subscription types it in the PC app with a server, a user and a password; the PC app seals that profile with keys
// derived from the code and drops it in a mailbox of the relay (a Cloudflare Worker that only sees a box id and an
// encrypted body). The app polls its box, opens the body and handles the profile like a manual entry.
// Reference: tools/relay/relay.mjs; the unit tests check tools/relay/vectors.json byte for byte.

/// Codes, keys, sealing and opening. Pure functions (no log, no state): the unit tests call them directly.
enum RelayCrypto {
    /// Crockford base32 (no I, L, O, U).
    static let alphabet: [Character] = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    static let salt = "playertv-relay-v1"
    static let iterations: UInt32 = 100_000

    struct Keys: Sendable, Equatable {
        /// Box id: 64 lowercase hex characters (PBKDF2 bytes 0 to 31).
        let id: String
        /// AES-256 key (bytes 32 to 63).
        let enc: Data
        /// HMAC-SHA256 key (bytes 64 to 95).
        let mac: Data
    }

    enum Failure: Error, Equatable {
        case format, mac, padding, json

        /// For the log: « Relais : profil illisible (HMAC) ».
        var label: String {
            switch self {
            case .format: return "format"
            case .mac: return "HMAC"
            case .padding: return "déchiffrement"
            case .json: return "JSON"
            }
        }
    }

    /// A new code: 8 symbols (40 bits) from the system's secure random generator.
    static func newCode() -> String {
        var bytes = [UInt8](repeating: 0, count: 5)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            var g = SystemRandomNumberGenerator()   // also a secure generator on Apple systems
            for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255, using: &g) }
        }
        var n: UInt64 = 0
        for b in bytes { n = (n << 8) | UInt64(b) }
        var out = [Character](repeating: "0", count: 8)
        for i in stride(from: 7, through: 0, by: -1) {
            out[i] = alphabet[Int(n & 31)]
            n >>= 5
        }
        return String(out)
    }

    /// As shown: « K7P2-9XQM ».
    static func display(_ code: String) -> String {
        guard code.count == 8 else { return code }
        return String(code.prefix(4)) + "-" + String(code.suffix(4))
    }

    /// What a person typed → the 8 symbols, or nil. Case, spaces, « - », « _ » and « . » ignored; O → 0, I and L → 1.
    static func normalize(_ typed: String) -> String? {
        var out = ""
        for ch in typed.uppercased() {
            if ch.isWhitespace || ch == "-" || ch == "_" || ch == "." { continue }
            let c: Character = ch == "O" ? "0" : ((ch == "I" || ch == "L") ? "1" : ch)
            guard alphabet.contains(c) else { return nil }
            out.append(c)
        }
        return out.count == 8 ? out : nil
    }

    /// PBKDF2-HMAC-SHA256(code, salt, 100 000) → 96 bytes: box id | AES key | HMAC key. About 0.1 s: never on the
    /// main thread (RelayClient computes it once in the background).
    static func keys(_ code: String) -> Keys {
        let password = Array(code.utf8)
        let saltBytes = Array(salt.utf8)
        var out = [UInt8](repeating: 0, count: 96)
        let outCount = out.count
        let status = password.withUnsafeBufferPointer { pw in
            pw.baseAddress!.withMemoryRebound(to: CChar.self, capacity: pw.count) { pwc in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pwc, pw.count, saltBytes, saltBytes.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), iterations, &out, outCount)
            }
        }
        precondition(status == Int32(kCCSuccess), "PBKDF2 impossible (\(status))")
        return Keys(id: hex(out[0..<32]), enc: Data(out[32..<64]), mac: Data(out[64..<96]))
    }

    /// Profile JSON → body: base64( 0x01 | IV | AES-256-CBC/PKCS7(JSON) | HMAC-SHA256(mac key, 0x01|IV|cipher) ).
    /// The app never seals (only the PC app does); kept for the tests, which compare it with the vectors.
    static func seal(_ keys: Keys, json: Data, iv: Data) -> String? {
        guard iv.count == 16, let cipher = aes(CCOperation(kCCEncrypt), key: keys.enc, iv: iv, json) else { return nil }
        var head = Data([1])
        head.append(iv)
        head.append(cipher)
        let tag = HMAC<SHA256>.authenticationCode(for: head, using: SymmetricKey(data: keys.mac))
        head.append(contentsOf: Array(tag))
        return head.base64EncodedString()
    }

    /// Body → the profile JSON (UTF-8 bytes). Version first, then the HMAC in constant time, and only then AES.
    static func open(_ keys: Keys, body: String) throws -> Data {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let raw = Data(base64Encoded: text), raw.count >= 1 + 16 + 16 + 32, raw.first == 1 else { throw Failure.format }
        let bytes = [UInt8](raw)
        let head = Data(bytes[0..<(bytes.count - 32)])
        let tag = Data(bytes[(bytes.count - 32)...])
        guard HMAC<SHA256>.isValidAuthenticationCode(tag, authenticating: head, using: SymmetricKey(data: keys.mac)) else {
            throw Failure.mac
        }
        let iv = Data(bytes[1..<17])
        let cipher = Data(bytes[17..<(bytes.count - 32)])
        guard cipher.count % 16 == 0, let plain = aes(CCOperation(kCCDecrypt), key: keys.enc, iv: iv, cipher) else {
            throw Failure.padding
        }
        return plain
    }

    /// SHA-256 of a body (hex): the bodies already handled are remembered by this print.
    static func fingerprint(_ body: String) -> String {
        hex(Array(SHA256.hash(data: Data(body.trimmingCharacters(in: .whitespacesAndNewlines).utf8))))
    }

    static func hex<S: Sequence>(_ bytes: S) -> String where S.Element == UInt8 {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func aes(_ op: CCOperation, key: Data, iv: Data, _ input: Data) -> Data? {
        guard key.count == kCCKeySizeAES256 else { return nil }
        var out = [UInt8](repeating: 0, count: input.count + kCCBlockSizeAES128)
        var moved = 0
        let outCount = out.count
        let status = key.withUnsafeBytes { k in
            iv.withUnsafeBytes { v in
                input.withUnsafeBytes { i in
                    CCCrypt(op, CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                            k.baseAddress, key.count, v.baseAddress, i.baseAddress, input.count,
                            &out, outCount, &moved)
                }
            }
        }
        guard status == CCCryptorStatus(kCCSuccess) else { return nil }
        return Data(out[0..<moved])
    }
}

/// The profile inside a body (unknown fields ignored).
///   {"v":1,"type":"xtream","name":"Maison","host":"http://serveur:8080","user":"…","pass":"…","sent":1764950400}
///   {"v":1,"type":"m3u","name":"Liste","url":"http://serveur/get.php?…","sent":1764950400}
struct RelayProfile: Equatable {
    var type: SourceConfig.Kind
    var name = ""
    var host = ""
    var user = ""
    var pass = ""
    var url = ""
    var sent: Int64 = 0

    static func parse(_ json: Data) throws -> RelayProfile {
        guard let o = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] else { throw RelayCrypto.Failure.json }
        func text(_ k: String) -> String {
            if let s = o[k] as? String { return s }
            if let n = o[k] as? NSNumber { return n.stringValue }
            return ""
        }
        var p: RelayProfile
        switch text("type") {
        case "xtream":
            p = RelayProfile(type: .xtream, host: text("host"), user: text("user"), pass: text("pass"))
            guard !p.host.trimmingCharacters(in: .whitespaces).isEmpty, !p.user.isEmpty, !p.pass.isEmpty else {
                throw RelayCrypto.Failure.json
            }
        case "m3u":
            p = RelayProfile(type: .m3u, url: text("url"))
            guard !p.url.trimmingCharacters(in: .whitespaces).isEmpty else { throw RelayCrypto.Failure.json }
        default:
            throw RelayCrypto.Failure.json
        }
        p.name = text("name").trimmingCharacters(in: .whitespacesAndNewlines)
        p.sent = (o["sent"] as? NSNumber)?.int64Value ?? 0
        return p
    }

    /// The profile as the connection form would build it (same address rules as a manual entry).
    var config: SourceConfig {
        var c = SourceConfig()
        c.type = type
        c.name = name
        if type == .xtream {
            var h = host.trimmingCharacters(in: .whitespacesAndNewlines)
            if !h.lowercased().hasPrefix("http://") && !h.lowercased().hasPrefix("https://") { h = "http://" + h }
            c.host = h
            c.username = user.trimmingCharacters(in: .whitespacesAndNewlines)
            c.password = pass
            c.xtreamExt = "m3u8"
        } else {
            c.m3uUrl = url.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return c
    }
}

/// When to ask the relay again (pure, tested).
enum RelaySchedule {
    /// The onboarding screen polls every 10 s for the first 10 minutes, then every 60 s, and stops after 1 hour.
    static let defaultLimit: TimeInterval = 3600
    /// « Recevoir un profil » (Réglages): 3 minutes at most, every 10 s.
    static let receiveLimit: TimeInterval = 180

    /// Seconds to wait before the next request; nil = stop. `errors` = network errors in a row (10, 20, 40, then 60 s).
    static func delay(elapsed: TimeInterval, errors: Int, limit: TimeInterval) -> TimeInterval? {
        if elapsed >= limit { return nil }
        if errors > 0 { return [10, 20, 40, 60][min(errors - 1, 3)] }
        return elapsed < limit / 6 ? 10 : 60
    }
}

/// The bodies already handled (SHA-256), with what became of them. Kept on the device (UserDefaults), 12 at most.
enum RelaySeen {
    enum Outcome: String, Codable { case added, refused, unreadable, failed }

    struct Entry: Codable, Equatable {
        let hash: String
        let outcome: Outcome
    }

    static let key = "relaySeen"
    static let max = 12

    static func all() -> [Entry] { Prefs.get(key, [Entry].self) ?? [] }

    static func outcome(_ hash: String) -> Outcome? { all().first { $0.hash == hash }?.outcome }

    static func remember(_ hash: String, _ outcome: Outcome) {
        var list = all().filter { $0.hash != hash }
        list.insert(Entry(hash: hash, outcome: outcome), at: 0)
        Prefs.set(key, Array(list.prefix(max)))
    }
}

/// The device code, the polling of the box and what happens to a profile received.
@MainActor
final class RelayClient: ObservableObject {
    static let shared = RelayClient()

    enum Phase: Equatable {
        /// Onboarding screen not shown (or no relay).
        case idle
        /// Polling (onboarding).
        case waiting
        /// Stopped after 1 hour: a touch starts it again.
        case stopped
        /// A profile arrived and is being checked.
        case checking
    }

    /// A profile received from Réglages → « Recevoir un profil », waiting for Oui / Non.
    struct Offer: Identifiable, Equatable {
        let id: String          // fingerprint of the body
        let config: SourceConfig
        let boxId: String
    }

    /// A profile whose check failed: the connection form shows it with the usual error.
    struct Prefill: Equatable {
        let token = UUID()
        let config: SourceConfig
    }

    /// The relay address (Info.plist PTRelayURL = build setting RELAY_URL). Empty = the whole feature is hidden.
    let base: URL?
    var enabled: Bool { base != nil }
    /// The 8 symbols (empty when the feature is hidden).
    let code: String
    var display: String { RelayCrypto.display(code) }

    @Published private(set) var phase: Phase = .idle
    /// End of the « Recevoir un profil » session (Réglages), nil when none runs.
    @Published private(set) var receiveUntil: Date?
    @Published var offer: Offer?
    @Published private(set) var prefill: Prefill?

    private enum Mode { case onboarding, receive }
    private var mode: Mode?
    private var loop: Task<Void, Never>?
    private var keysTask: Task<RelayCrypto.Keys, Never>?
    private let session: URLSession = {
        // Its own session: « Redémarrer la connexion » (Net.reset) must not cancel the relay's requests.
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.timeoutIntervalForResource = 30
        c.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        c.urlCache = nil
        c.httpAdditionalHeaders = ["User-Agent": "PlayerTV-iOS/\(AppInfo.version)"]
        return URLSession(configuration: c)
    }()

    /// Seconds after which the onboarding screen stops polling (1 h; -PTRelayLimit for the screenshots).
    private var limit: TimeInterval {
        let v = UserDefaults.standard.double(forKey: "PTRelayLimit")
        return v > 0 ? v : RelaySchedule.defaultLimit
    }

    private init() {
        base = Self.relayURL()
        guard base != nil else { code = ""; return }
        // -PTRelayCode (screenshots): a fixed code, so the CI can drop a profile in its box.
        if let seed = UserDefaults.standard.string(forKey: "PTRelayCode").flatMap(RelayCrypto.normalize) {
            Prefs.setString("relayCode", seed)
        }
        if let saved = RelayCrypto.normalize(Prefs.string("relayCode")) {
            code = saved
        } else {
            code = RelayCrypto.newCode()
            Prefs.setString("relayCode", code)
        }
        let c = code
        keysTask = Task.detached(priority: .utility) { RelayCrypto.keys(c) }
    }

    nonisolated static func relayURL() -> URL? {
        let raw = (Bundle.main.object(forInfoDictionaryKey: "PTRelayURL") as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !raw.contains("$("), let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host != nil else { return nil }
        return url
    }

    /// « relais 127.0.0.1:8787 » in the log.
    private var hostLabel: String {
        guard let b = base, let h = b.host else { return "?" }
        return b.port.map { "\(h):\($0)" } ?? h
    }

    /// The first line of each start.
    func logStart() {
        if enabled {
            AppLog.i("Activation", "Activation à distance : code de l'appareil \(display), relais \(hostLabel)")
        } else {
            AppLog.i("Activation", "Activation à distance désactivée (pas d'adresse de relais)")
        }
    }

    // MARK: onboarding screen

    /// The onboarding screen is visible and the app in front: poll (the counters start from zero).
    func startWaiting() {
        guard enabled, mode == nil else { return }
        prefill = nil
        start(.onboarding)
    }

    /// Onboarding screen hidden or app in the background.
    func stopWaiting() {
        guard mode == .onboarding else { return }
        stop()
        if phase != .checking { phase = .idle }
    }

    /// « Attente arrêtée » touched: polling again for an hour.
    func restartWaiting() {
        guard enabled, mode == nil else { return }
        AppLog.i("Activation", "Relais : attente relancée")
        start(.onboarding)
    }

    // MARK: Réglages → « Recevoir un profil »

    func startReceive() {
        guard enabled, mode == nil else { return }
        AppLog.i("Activation", "Relais : « Recevoir un profil » (3 min au plus)")
        start(.receive)
    }

    func stopReceive(_ why: String = "arrêtée") {
        guard mode == .receive else { return }
        stop()
        AppLog.i("Activation", "Relais : réception \(why)")
    }

    /// Oui: added and activated like a manual entry. False when the check failed (the form then shows it).
    func accept(_ o: Offer) async -> Bool {
        offer = nil
        guard let model = AppModel.current else { return false }
        AppLog.i("Activation", "Relais : profil accepté (Oui)")
        let ok = await model.verifyAndAdd(o.config)
        RelaySeen.remember(o.id, ok ? .added : .failed)
        if ok { delete(o.boxId) }
        return ok
    }

    /// Non: the box is emptied, the body remembered, nothing changes.
    func refuse(_ o: Offer) {
        offer = nil
        AppLog.i("Activation", "Relais : profil refusé (Non), rien ne change")
        RelaySeen.remember(o.id, .refused)
        delete(o.boxId)
    }

    // MARK: polling

    private func start(_ m: Mode) {
        mode = m
        if m == .onboarding { phase = .waiting } else { receiveUntil = Date().addingTimeInterval(RelaySchedule.receiveLimit) }
        loop = Task { [weak self] in await self?.run(m) }
    }

    private func stop() {
        loop?.cancel()
        loop = nil
        mode = nil
        receiveUntil = nil
    }

    private enum Fetch { case empty, body(String), failure(String), cancelled }

    private func run(_ m: Mode) async {
        guard let keys = await keysTask?.value else { return }
        let startedAt = Date()
        let lim = m == .onboarding ? limit : RelaySchedule.receiveLimit
        var errors = 0
        var cadence: TimeInterval = 0
        while !Task.isCancelled {
            let result = await fetch(keys.id)
            if Task.isCancelled { return }
            switch result {
            case .cancelled:
                return
            case .empty:
                if errors > 0 { AppLog.i("Activation", "Relais : joignable à nouveau"); cadence = 0 }
                errors = 0
            case .body(let body):
                if errors > 0 { cadence = 0 }
                errors = 0
                if await handle(body, keys: keys, mode: m) { return }
                if Task.isCancelled { return }
            case .failure(let why):
                errors += 1
                let next = RelaySchedule.delay(elapsed: 0, errors: errors, limit: .infinity) ?? 60
                // One line per change: 10, 20, 40, then 60 s (and nothing more while it stays at 60 s).
                if errors <= 4 { AppLog.w("Activation", "Relais : erreur réseau \(why) (nouvel essai dans \(Int(next)) s)") }
            }
            let elapsed = Date().timeIntervalSince(startedAt)
            guard let wait = RelaySchedule.delay(elapsed: elapsed, errors: errors, limit: lim) else {
                if m == .onboarding {
                    AppLog.i("Activation", "Relais : attente arrêtée au bout de \(Self.minutes(lim)) (toucher pour relancer)")
                    mode = nil; loop = nil
                    phase = .stopped
                } else {
                    AppLog.i("Activation", "Relais : réception arrêtée au bout de \(Self.minutes(lim)) sans profil")
                    mode = nil; loop = nil
                    receiveUntil = nil
                }
                return
            }
            if errors == 0 && wait != cadence {
                cadence = wait
                AppLog.i("Activation", "Relais : attente d'un profil (toutes les \(Int(wait)) s)")
            }
            // The last wait ends at the limit (a last request, then the stop), not up to 60 s after it.
            let sleep = max(min(wait, lim - elapsed), 0.5)
            try? await Task.sleep(nanoseconds: UInt64(sleep * 1_000_000_000))
        }
    }

    private static func minutes(_ s: TimeInterval) -> String {
        s >= 3600 && s.truncatingRemainder(dividingBy: 3600) == 0 ? "\(Int(s / 3600)) h" : (s >= 60 ? "\(Int(s / 60)) min" : "\(Int(s)) s")
    }

    private func boxURL(_ id: String) -> URL? { base?.appendingPathComponent("v1/box/\(id)") }

    private func fetch(_ id: String) async -> Fetch {
        guard let url = boxURL(id) else { return .failure("adresse invalide") }
        do {
            let (data, response) = try await session.data(from: url)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 404 { return .empty }
            if status == 200 { return .body(String(decoding: data, as: UTF8.self)) }
            return .failure("HTTP \(status)")
        } catch {
            if Task.isCancelled || (error as? URLError)?.code == .cancelled { return .cancelled }
            let ns = error as NSError
            return .failure("\(ns.domain) \(ns.code) « \(ns.localizedDescription) »")
        }
    }

    /// True when the polling stops here (profile added, or offer shown in Réglages).
    private func handle(_ body: String, keys: RelayCrypto.Keys, mode m: Mode) async -> Bool {
        let hash = RelayCrypto.fingerprint(body)
        if let seen = RelaySeen.outcome(hash) {
            // Already handled: nothing again. The box is emptied if it was added or refused.
            if seen == .added || seen == .refused { delete(keys.id) }
            return false
        }
        let profile: RelayProfile
        do {
            profile = try RelayProfile.parse(try RelayCrypto.open(keys, body: body))
        } catch {
            let f = (error as? RelayCrypto.Failure) ?? .format
            AppLog.w("Activation", "Relais : profil illisible (\(f.label)), ignoré")
            RelaySeen.remember(hash, .unreadable)
            return false
        }
        AppLog.i("Activation", "Relais : profil reçu (\(profile.type.rawValue), nom « \(profile.name) »)")
        let cfg = profile.config
        switch m {
        case .onboarding:
            guard let model = AppModel.current else { return false }
            phase = .checking
            let ok = await model.verifyAndAdd(cfg)
            RelaySeen.remember(hash, ok ? .added : .failed)
            if ok {
                delete(keys.id)
                mode = nil; loop = nil
                phase = .idle
                return true
            }
            AppLog.w("Activation", "Relais : vérification refusée, formulaire pré-rempli")
            prefill = Prefill(config: cfg)
            phase = .waiting
            return false
        case .receive:
            mode = nil; loop = nil
            receiveUntil = nil
            offer = Offer(id: hash, config: cfg, boxId: keys.id)
            return true
        }
    }

    /// DELETE of the box, once the profile is saved (or refused). Not tied to the polling (it may have stopped).
    private func delete(_ id: String) {
        guard let url = boxURL(id) else { return }
        let session = self.session
        Task.detached(priority: .utility) {
            for attempt in 1...3 {
                var req = URLRequest(url: url)
                req.httpMethod = "DELETE"
                if let res = try? await session.data(for: req), let st = (res.1 as? HTTPURLResponse)?.statusCode,
                   (200..<300).contains(st) {
                    AppLog.i("Activation", "Relais : boîte vidée")
                    return
                }
                if attempt < 3 { try? await Task.sleep(nanoseconds: UInt64(attempt) * 3_000_000_000) }
            }
            AppLog.w("Activation", "Relais : la boîte n'a pas pu être vidée (elle expire seule au bout de 24 h)")
        }
    }

    /// Touching the code copies it (to send it by message).
    func copyCode() {
        UIPasteboard.general.string = display
        AppLog.i("Activation", "Code de l'appareil copié")
    }
}
