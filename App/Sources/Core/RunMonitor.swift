import AVFoundation
import Foundation
import MetricKit
import Network
import UIKit
import os

/// What the app is doing, saved on disk all along: the next start reads it to tell how this run ended
/// (normal end, closed in the background, crash, or stopped abruptly while on screen).
struct RunState: Codable, Equatable {
    var version: String
    var started: Double              // seconds since 1970
    var updated: Double              // last sign of life (every 30 s on screen, and at every change)
    var phase: String                // "foreground", "background" or "ended"
    var playing: String?             // the video open at that moment, if any
    var memoryWarning: Double?       // last time iOS said memory was short
}

/// Watches the app's life for the log: crashes (Objective-C exceptions and fatal signals, written right away),
/// the end of the previous run, going to the background and back, screen lock, memory warnings, network
/// changes, sound interruptions, heat, and the crash / hang reports iOS sends (MetricKit).
@MainActor
enum RunMonitor {
    private static var state: RunState?
    private static var heartbeat: Timer?
    private static var observers: [NSObjectProtocol] = []
    private static let pathMonitor = NWPathMonitor()
    private static var lastNetwork: String?
    private static let diagnostics = DiagnosticsReceiver()

    nonisolated private static var folder: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Run", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    nonisolated private static var stateURL: URL { folder.appendingPathComponent("state.json") }
    nonisolated static var signalURL: URL { folder.appendingPathComponent("crash-signal.txt") }
    nonisolated static var exceptionURL: URL { folder.appendingPathComponent("crash-exception.txt") }

    /// Once, as early as possible (AppDelegate). Safe to call again: only the first call does something.
    static func install() {
        guard state == nil else { return }
        let previous = (try? Data(contentsOf: stateURL)).flatMap { try? JSONDecoder().decode(RunState.self, from: $0) }
        let signalText = (try? String(contentsOf: signalURL, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        let exceptionText = (try? String(contentsOf: exceptionURL, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        try? FileManager.default.removeItem(at: exceptionURL)
        installCrashCatchers()   // empties crash-signal.txt for this run

        let info = ProcessInfo.processInfo
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        let ram = Double(info.physicalMemory) / 1_073_741_824
        AppLog.i("App", "Démarrage de Player TV \(AppInfo.version) (\(build)) — iOS \(UIDevice.current.systemVersion), "
                 + "\(deviceModel), \(String(format: "%.0f", ram.rounded())) Go de mémoire"
                 + (info.isLowPowerModeEnabled ? ", mode économie d'énergie actif" : ""))
        if let v = verdict(previous: previous, signal: signalText, exception: exceptionText) {
            if v.anomaly { AppLog.e("Historique", v.text) } else { AppLog.i("Historique", v.text) }
        }

        let now = Date().timeIntervalSince1970
        state = RunState(version: AppInfo.version, started: now, updated: now, phase: "foreground", playing: nil, memoryWarning: nil)
        save()
        observeLife()
        startHeartbeat()
        watchNetwork()
        MXMetricManager.shared.add(diagnostics)
        crashTestIfAsked()
    }

    // MARK: previous run

    /// How the previous run ended, from what it left on disk. nil on the very first start.
    nonisolated static func verdict(previous: RunState?, signal: String?, exception: String?) -> (anomaly: Bool, text: String)? {
        func clock(_ t: Double) -> String {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
            return f.string(from: Date(timeIntervalSince1970: t))
        }
        let context = previous.map { p in
            " Dernier signe de vie : \(clock(p.updated)) (version \(p.version))"
                + (p.playing.map { " ; vidéo ouverte : \($0)" } ?? "") + "."
        } ?? ""
        if let exception, !exception.isEmpty {
            return (true, "L'exécution précédente s'est terminée par un PLANTAGE (exception : \(exception)).\(context)")
        }
        if let signal, !signal.isEmpty {
            return (true, "L'exécution précédente s'est terminée par un PLANTAGE (signal \(signal)).\(context)")
        }
        guard let p = previous else { return nil }
        switch p.phase {
        case "ended":
            return (false, "L'exécution précédente s'est terminée normalement.\(context)")
        case "background":
            return (false, "L'exécution précédente s'est arrêtée en arrière-plan (fermée depuis le sélecteur d'applis, "
                    + "ou libérée par iOS pour faire de la place) : c'est normal.\(context)")
        default:
            var t = "L'exécution précédente s'est arrêtée BRUTALEMENT alors qu'elle était à l'écran, sans plantage intercepté : "
                + "arrêt par iOS (mémoire saturée, appli bloquée trop longtemps) ou arrêt extérieur (réinstallation, outil de développement)."
            if let m = p.memoryWarning, p.updated - m < 180 { t += " iOS avait signalé un manque de mémoire à \(clock(m))." }
            return (true, t + context)
        }
    }

    // MARK: this run

    /// The video open now (nil when the player closes): saved so a crash report can say what was playing.
    static func setPlaying(_ what: String?) {
        state?.playing = what
        touch()
    }

    private static func touch() {
        state?.updated = Date().timeIntervalSince1970
        save()
    }

    private static func save() {
        guard let s = state, let data = try? JSONEncoder().encode(s) else { return }
        try? data.write(to: stateURL, options: .atomic)
    }

    private static func setPhase(_ phase: String) {
        state?.phase = phase
        touch()
    }

    private static func startHeartbeat() {
        heartbeat?.invalidate()
        heartbeat = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in MainActor.assumeIsolated { touch() } }
    }

    private static func observeLife() {
        let nc = NotificationCenter.default
        // Every block runs on the main queue (queue: .main), hence assumeIsolated.
        func on(_ name: Notification.Name, _ block: @escaping @MainActor (Notification) -> Void) {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { n in
                MainActor.assumeIsolated { block(n) }
            })
        }
        on(UIApplication.didEnterBackgroundNotification) { _ in
            heartbeat?.invalidate(); heartbeat = nil
            let playing = state?.playing != nil
            AppLog.i("App", "Appli en arrière-plan" + (playing ? " (vidéo ouverte : le son ou l'image dans l'image peuvent continuer)" : ""))
            setPhase("background")
            AppLog.flush()
        }
        on(UIApplication.willEnterForegroundNotification) { _ in
            AppLog.i("App", "Appli de retour à l'écran")
            setPhase("foreground")
            startHeartbeat()
        }
        on(UIApplication.willTerminateNotification) { _ in
            AppLog.i("App", "Appli fermée (par l'utilisateur ou par iOS)")
            setPhase("ended")
            AppLog.flush()
        }
        on(UIApplication.protectedDataWillBecomeUnavailableNotification) { _ in AppLog.i("App", "Écran verrouillé") }
        on(UIApplication.protectedDataDidBecomeAvailableNotification) { _ in AppLog.i("App", "Écran déverrouillé") }
        on(UIApplication.didReceiveMemoryWarningNotification) { _ in
            AppLog.w("Mémoire", "iOS signale un manque de mémoire : \(memorySummary())")
            state?.memoryWarning = Date().timeIntervalSince1970
            touch()
        }
        on(ProcessInfo.thermalStateDidChangeNotification) { _ in
            switch ProcessInfo.processInfo.thermalState {
            case .serious: AppLog.w("App", "L'appareil chauffe beaucoup : iOS peut ralentir la vidéo")
            case .critical: AppLog.e("App", "L'appareil est trop chaud : iOS ralentit fortement les applis")
            default: break
            }
        }
        on(Notification.Name.NSProcessInfoPowerStateDidChange) { _ in
            AppLog.i("App", ProcessInfo.processInfo.isLowPowerModeEnabled ? "Mode économie d'énergie activé" : "Mode économie d'énergie désactivé")
        }
        on(AVAudioSession.interruptionNotification) { n in
            let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if raw == AVAudioSession.InterruptionType.began.rawValue {
                AppLog.w("Son", "Son interrompu par iOS (appel, alarme, Siri ou autre appli)")
            } else if raw == AVAudioSession.InterruptionType.ended.rawValue {
                AppLog.i("Son", "Fin de l'interruption du son")
            }
        }
        on(AVAudioSession.routeChangeNotification) { n in
            let raw = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            guard let reason = raw.flatMap(AVAudioSession.RouteChangeReason.init(rawValue:)),
                  reason == .newDeviceAvailable || reason == .oldDeviceUnavailable else { return }
            let outputs = AVAudioSession.sharedInstance().currentRoute.outputs.map { portName($0.portType) }.joined(separator: ", ")
            AppLog.i("Son", "Sortie du son : \(outputs.isEmpty ? "aucune" : outputs)")
        }
    }

    private static func portName(_ t: AVAudioSession.Port) -> String {
        switch t {
        case .builtInSpeaker: return "haut-parleur"
        case .builtInReceiver: return "écouteur interne"
        case .headphones: return "casque filaire"
        case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE: return "Bluetooth"
        case .airPlay: return "AirPlay"
        case .HDMI: return "HDMI"
        case .usbAudio: return "USB"
        case .carAudio: return "voiture"
        default: return "autre"
        }
    }

    /// Network type changes only (never an address): Wi-Fi, mobile data, none.
    private static func watchNetwork() {
        pathMonitor.pathUpdateHandler = { path in MainActor.assumeIsolated {
            let kind: String
            if path.status != .satisfied { kind = "aucune connexion" }
            else if path.usesInterfaceType(.wifi) { kind = "Wi-Fi" }
            else if path.usesInterfaceType(.cellular) { kind = "données mobiles" }
            else if path.usesInterfaceType(.wiredEthernet) { kind = "câble" }
            else { kind = "autre" }
            let text = kind + (path.isConstrained ? " (mode données réduites)" : "")
            guard text != lastNetwork else { return }
            let first = lastNetwork == nil
            lastNetwork = text
            if path.status != .satisfied { AppLog.w("Réseau", "Réseau : \(text)") }
            else { AppLog.i("Réseau", first ? "Réseau au démarrage : \(text)" : "Réseau : \(text)") }
        } }
        pathMonitor.start(queue: .main)
    }

    // MARK: memory and device

    /// "312 Mo utilisés, 1 450 Mo encore disponibles avant arrêt par iOS".
    nonisolated static func memorySummary() -> String {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        let used = kr == KERN_SUCCESS ? "\(info.phys_footprint / 1_048_576) Mo utilisés" : "mémoire utilisée inconnue"
        let left = os_proc_available_memory()
        return left > 0 ? "\(used), \(left / 1_048_576) Mo encore disponibles avant arrêt par iOS" : used
    }

    /// "iPhone15,2" on a device, "iPhone17,1 (simulateur)" in the simulator.
    nonisolated static var deviceModel: String {
        if let sim = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return "\(sim) (simulateur)" }
        var u = utsname()
        uname(&u)
        return withUnsafeBytes(of: &u.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    // MARK: crashes

    nonisolated private static func installCrashCatchers() {
        previousExceptionHandler = NSGetUncaughtExceptionHandler()
        NSSetUncaughtExceptionHandler { exception in
            let head = "\(exception.name.rawValue) : \(exception.reason ?? "sans détail")"
            try? Data(head.utf8).write(to: RunMonitor.exceptionURL)
            let stack = exception.callStackSymbols.prefix(40).map { "    " + $0 }.joined(separator: "\n")
            AppLog.writeNow("E", "PLANTAGE", "Exception non gérée : \(head)\n\(stack)")
            previousExceptionHandler?(exception)
        }
        // Fatal signals: the handler may only use async-signal-safe calls, so the texts are prepared now and the
        // file is opened now; the handler writes one line with write(2), then lets the crash continue.
        let texts: [Int32: String] = [
            SIGABRT: "SIGABRT : arrêt demandé par le code (exception, erreur interne)",
            SIGSEGV: "SIGSEGV : accès mémoire invalide",
            SIGBUS: "SIGBUS : accès mémoire invalide",
            SIGILL: "SIGILL : instruction illégale",
            SIGFPE: "SIGFPE : erreur de calcul",
            SIGTRAP: "SIGTRAP : erreur fatale du code Swift (valeur absente, index hors limites…)",
        ]
        let table = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: 32)
        table.initialize(repeating: nil, count: 32)
        for (sig, text) in texts { table[Int(sig)] = strdup(text + "\n") }
        signalTexts = table
        crashFD = open(signalURL.path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        for sig in texts.keys { signal(sig, ptvSignalHandler) }
    }

    /// Screenshot runs only (launch argument -PTCrashTest exception|swift): crashes on purpose after 2 s, so CI
    /// can check that the next start reports it. Never set on a real device.
    private static func crashTestIfAsked() {
        guard let kind = UserDefaults.standard.string(forKey: "PTCrashTest") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            AppLog.i("Test", "Plantage volontaire de test (\(kind))")
            AppLog.flush()
            if kind == "exception" {
                NSException(name: .rangeException, reason: "test de plantage volontaire", userInfo: nil).raise()
            } else {
                let missing = Int(UserDefaults.standard.string(forKey: "PTNothing") ?? "x")!
                AppLog.i("Test", "\(missing)")
            }
        }
    }
}

private var crashFD: Int32 = -1
private var signalTexts: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
private var previousExceptionHandler: (@convention(c) (NSException) -> Void)?

private func ptvSignalHandler(_ sig: Int32) {
    if crashFD >= 0, sig > 0, sig < 32, let table = signalTexts, let text = table[Int(sig)] {
        _ = write(crashFD, text, strlen(text))
    }
    signal(sig, SIG_DFL)
    raise(sig)
}

/// Crash, hang, CPU and disk reports that iOS gathers and hands to the app (at its next start at the latest).
final class DiagnosticsReceiver: NSObject, MXMetricManagerSubscriber {
    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for p in payloads {
            for c in p.crashDiagnostics ?? [] {
                var parts = ["version \(c.applicationVersion)"]
                if let s = c.signal { parts.append("signal \(s)") }
                if let t = c.exceptionType { parts.append("type d'exception \(t)") }
                if let code = c.exceptionCode { parts.append("code \(code)") }
                if let r = c.terminationReason { parts.append("raison : \(r)") }
                if #available(iOS 17.0, *), let r = c.exceptionReason {
                    parts.append("exception \(r.exceptionName) : \(r.composedMessage)")
                }
                AppLog.e("iOS", "Rapport d'iOS : PLANTAGE — " + parts.joined(separator: " ; "))
            }
            for h in p.hangDiagnostics ?? [] {
                let s = h.hangDuration.converted(to: .seconds).value
                AppLog.w("iOS", String(format: "Rapport d'iOS : appli bloquée pendant %.1f s (version %@)", s, h.applicationVersion))
            }
            for c in p.cpuExceptionDiagnostics ?? [] {
                let s = c.totalCPUTime.converted(to: .seconds).value
                AppLog.w("iOS", String(format: "Rapport d'iOS : processeur trop utilisé (%.0f s de calcul)", s))
            }
            for d in p.diskWriteExceptionDiagnostics ?? [] {
                let mb = d.totalWritesCaused.converted(to: .megabytes).value
                AppLog.w("iOS", String(format: "Rapport d'iOS : trop d'écritures sur le disque (%.0f Mo)", mb))
            }
            if #available(iOS 16.0, *) {
                for l in p.appLaunchDiagnostics ?? [] {
                    let s = l.launchDuration.converted(to: .seconds).value
                    AppLog.w("iOS", String(format: "Rapport d'iOS : démarrage lent (%.1f s)", s))
                }
            }
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd-HHmmss"
            let json = String(decoding: p.jsonRepresentation(), as: UTF8.self)
            AppLog.saveAttachment("diagnostic-ios-\(f.string(from: p.timeStampEnd)).json", json)
        }
    }
}
