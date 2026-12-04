import Foundation
import Security

/// Profiles (with their passwords) live in the Keychain. If the Keychain can't be used (an unsigned simulator
/// build has no Keychain access), they go to a protected file in Application Support instead.
enum ProfileVault {
    private static let service = "io.github.sapewm.playertv"
    private static let account = "profiles"

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("profiles.json")
    }

    static func load() -> [SourceConfig] {
        let data = keychainRead() ?? (try? Data(contentsOf: fileURL))
        guard let data else { return [] }
        return (try? JSONDecoder().decode([SourceConfig].self, from: data)) ?? []
    }

    static func save(_ list: [SourceConfig]) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        if keychainWrite(data) {
            try? FileManager.default.removeItem(at: fileURL)
        } else {
            try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    private static func baseQuery() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    private static func keychainRead() -> Data? {
        var q = baseQuery()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    private static func keychainWrite(_ data: Data) -> Bool {
        let q = baseQuery()
        let update = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return true }
        var add = q
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    static func wipe() {
        SecItemDelete(baseQuery() as CFDictionary)
        try? FileManager.default.removeItem(at: fileURL)
    }
}

/// Small JSON values kept in UserDefaults (favourites, history, resume points, settings).
enum Prefs {
    private static let d = UserDefaults.standard

    static func get<T: Decodable>(_ key: String, _ type: T.Type) -> T? {
        guard let data = d.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func set<T: Encodable>(_ key: String, _ value: T) {
        if let data = try? JSONEncoder().encode(value) { d.set(data, forKey: key) }
    }

    static func string(_ key: String, _ def: String = "") -> String { d.string(forKey: key) ?? def }
    static func setString(_ key: String, _ v: String) { d.set(v, forKey: key) }
    static func int(_ key: String, _ def: Int) -> Int { d.object(forKey: key) == nil ? def : d.integer(forKey: key) }
    static func setInt(_ key: String, _ v: Int) { d.set(v, forKey: key) }
    static func double(_ key: String, _ def: Double) -> Double { d.object(forKey: key) == nil ? def : d.double(forKey: key) }
    static func setDouble(_ key: String, _ v: Double) { d.set(v, forKey: key) }

    static func wipe() {
        if let id = Bundle.main.bundleIdentifier { d.removePersistentDomain(forName: id) }
    }
}

/// Raw server answers kept on disk per profile, so the lists show at once on the next start
/// (refreshed in the background after 6 hours, or from Réglages).
enum CatalogCache {
    static let maxAge: TimeInterval = 6 * 3600

    private static func dir(_ key: String) -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let d = caches.appendingPathComponent("Catalog", isDirectory: true).appendingPathComponent(key, isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func write(_ key: String, _ name: String, _ data: Data) {
        try? data.write(to: dir(key).appendingPathComponent(name + ".json"), options: .atomic)
    }

    /// The cached data and when it was saved.
    static func read(_ key: String, _ name: String) -> (Data, Date)? {
        let url = dir(key).appendingPathComponent(name + ".json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        return (data, date)
    }

    static func clear(_ key: String) {
        try? FileManager.default.removeItem(at: dir(key))
    }

    static func clearAll() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        try? FileManager.default.removeItem(at: caches.appendingPathComponent("Catalog", isDirectory: true))
    }
}
