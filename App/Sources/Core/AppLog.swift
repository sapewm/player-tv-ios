import Foundation

/// The app's activity log: one file per day in Documents/Journal, kept 3 days. Shareable from Réglages, and
/// visible in the Files app (On My iPhone > Player TV > Journal) and in the PC's file sharing (iTunes, Finder).
///
/// It never contains a server address, an IP address or credentials: every line goes through `sanitize`,
/// which removes URLs, IP addresses, e-mail addresses and the active profile's host, user name and password.
/// Errors are logged by domain and code only (their descriptions can contain the stream URL).
final class AppLog {
    static let shared = AppLog()

    private let queue = DispatchQueue(label: "playertv.log", qos: .utility)
    private var secrets: [String] = []
    private let dayFormat: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
    }()
    private let timeFormat: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"; return f
    }()

    /// Documents/Journal: the only folder of Documents (shown in the Files app and the PC's file sharing).
    static var folder: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("Journal", isDirectory: true)
    }

    /// Where the logs were up to v1.1 (moved to [folder] on the first start of v1.2).
    private static var oldFolder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Logs", isDirectory: true)
    }

    private init() {
        queue.async {
            AppLog.migrate()
            self.purge()
        }
    }

    private static func migrate() {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let old = try? fm.contentsOfDirectory(at: oldFolder, includingPropertiesForKeys: nil) else { return }
        for f in old where f.pathExtension == "log" {
            let dest = folder.appendingPathComponent(f.lastPathComponent)
            if let data = try? Data(contentsOf: f) {
                if fm.fileExists(atPath: dest.path), let h = try? FileHandle(forWritingTo: dest) {
                    // Today's file already started in the new folder: the older lines go first.
                    let newer = (try? Data(contentsOf: dest)) ?? Data()
                    h.truncateFile(atOffset: 0); h.write(data); h.write(newer); try? h.close()
                } else {
                    try? data.write(to: dest)
                }
            }
            try? fm.removeItem(at: f)
        }
        try? fm.removeItem(at: oldFolder)
    }

    /// Waits until every line already logged is in the file (before the app goes to the background).
    static func flush() { shared.queue.sync {} }

    /// Writes one line right away, outside the log queue: for a crash, when the process is about to die.
    static func writeNow(_ level: String, _ tag: String, _ message: String) {
        let date = Date()
        let line = "\(shared.timeFormat.string(from: date)) \(level) [\(tag)] \(sanitize(message, secrets: shared.secrets))\n"
        shared.append(line, day: shared.dayFormat.string(from: date))
    }

    /// Words that must never reach the log (the active profile's host, user and password).
    func setSecrets(_ values: [String]) {
        let clean = values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { $0.count >= 3 }
        queue.async { self.secrets = clean.sorted { $0.count > $1.count } }
    }

    static func i(_ tag: String, _ message: String) { shared.write("I", tag, message) }
    static func w(_ tag: String, _ message: String) { shared.write("W", tag, message) }
    static func e(_ tag: String, _ message: String) { shared.write("E", tag, message) }

    /// An error reduced to its domain and code: safe to log.
    static func describe(_ error: Error) -> String {
        if let n = error as? NetError {
            switch n {
            case .http(let c): return "HTTP \(c)"
            case .badData: return "données illisibles"
            case .badAddress: return "adresse invalide"
            }
        }
        let ns = error as NSError
        return "\(ns.domain) \(ns.code)"
    }

    private func write(_ level: String, _ tag: String, _ message: String) {
        let date = Date()
        queue.async {
            let line = "\(self.timeFormat.string(from: date)) \(level) [\(tag)] \(AppLog.sanitize(message, secrets: self.secrets))\n"
            self.append(line, day: self.dayFormat.string(from: date))
            #if DEBUG
            print(line, terminator: "")
            #endif
        }
    }

    private static let maxFileBytes: UInt64 = 5 << 20   // a runaway loop can't fill the phone

    private func append(_ line: String, day: String) {
        let url = AppLog.folder.appendingPathComponent("ptv-\(day).log")
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            try? fm.createDirectory(at: AppLog.folder, withIntermediateDirectories: true)
            fm.createFile(atPath: url.path, contents: nil)
        }
        if let h = try? FileHandle(forWritingTo: url) {
            let end = h.seekToEndOfFile()
            if end < AppLog.maxFileBytes { h.write(Data(line.utf8)) }
            try? h.close()
        }
    }

    /// A text saved next to the log (MetricKit diagnostic), cleaned like every log line.
    static func saveAttachment(_ name: String, _ text: String) {
        shared.queue.async {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? Data(sanitize(text, secrets: shared.secrets).utf8).write(to: folder.appendingPathComponent(name))
        }
    }

    private func purge() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: AppLog.folder, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let limit = Date().addingTimeInterval(-3 * 24 * 3600)
        for f in files where f.pathExtension == "log" || f.pathExtension == "json" {
            let d = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
            if d < limit { try? fm.removeItem(at: f) }
        }
    }

    /// Today's and the previous days' log files, newest first.
    static func files() -> [URL] {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "log" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// Everything « Partager le journal » sends: the day files and the iOS diagnostics (crash, hang…).
    static func shareables() -> [URL] {
        let fm = FileManager.default
        let all = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files() + all.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    private static let urlRegex = try! NSRegularExpression(pattern: #"[A-Za-z][A-Za-z0-9+.\-]*://[^\s"'<>]+"#)
    private static let ipRegex = try! NSRegularExpression(pattern: #"(?<![\d.])\d{1,3}(?:\.\d{1,3}){3}(?::\d+)?(?![\d.])"#)
    private static let mailRegex = try! NSRegularExpression(pattern: #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#)
    private static let queryRegex = try! NSRegularExpression(pattern: #"(?i)(username|password|user|pass)=[^&\s]+"#)

    /// Removes anything that could identify the server or the account.
    static func sanitize(_ text: String, secrets: [String]) -> String {
        var s = text
        for secret in secrets where !secret.isEmpty {
            s = s.replacingOccurrences(of: secret, with: "•••", options: .caseInsensitive)
        }
        for (re, repl) in [(urlRegex, "<adresse>"), (mailRegex, "<e-mail>"), (ipRegex, "<ip>"), (queryRegex, "$1=•••")] {
            s = re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: repl)
        }
        return s
    }
}
