// Texts added in v1.4 (FR / EN / AR): remote activation by code.

extension Tx {
    private func q(_ fr: String, _ en: String, _ ar: String) -> String { i == 1 ? en : (i == 2 ? ar : fr) }

    var relayCodeTitle: String { q("Code de cet appareil :", "This device's code:", "رمز هذا الجهاز:") }
    var relayCodeRow: String { q("Code de cet appareil", "This device's code", "رمز هذا الجهاز") }
    var relayHelp: String {
        q("Donne ce code à la personne qui gère ton abonnement : le profil arrivera tout seul ici.",
          "Give this code to the person who manages your subscription: the profile will arrive here by itself.",
          "أعطِ هذا الرمز للشخص الذي يدير اشتراكك: سيصل الملف الشخصي إلى هنا تلقائياً.")
    }
    var relayTapToCopy: String { q("Touche le code pour le copier.", "Tap the code to copy it.", "المس الرمز لنسخه.") }
    var relayWaiting: String { q("En attente d'un profil…", "Waiting for a profile…", "في انتظار ملف شخصي…") }
    var relayChecking: String { q("Profil reçu : vérification…", "Profile received: checking…", "تم استلام الملف: جارٍ التحقق…") }
    var relayStopped: String {
        q("Attente arrêtée. Touche ici pour relancer.", "Waiting stopped. Tap here to start again.", "توقف الانتظار. المس هنا لإعادة التشغيل.")
    }
    var relayOr: String { q("ou connecte-toi toi-même", "or connect yourself", "أو اتصل بنفسك") }
    var relayCopied: String { q("Code copié", "Code copied", "تم نسخ الرمز") }
    var relaySection: String { q("Activation à distance", "Remote activation", "التفعيل عن بُعد") }
    var relayReceive: String { q("Recevoir un profil", "Receive a profile", "استلام ملف شخصي") }
    var relayStop: String { q("Arrêter", "Stop", "إيقاف") }
    func relayReceiving(_ left: String) -> String {
        q("En attente d'un profil… \(left)", "Waiting for a profile… \(left)", "في انتظار ملف شخصي… \(left)")
    }
    var relaySettingsHint: String {
        q("Donne ce code à la personne qui gère ton abonnement, puis touche « Recevoir un profil » : il arrivera ici en quelques secondes. Rien n'est remplacé sans ton accord.",
          "Give this code to the person who manages your subscription, then tap “Receive a profile”: it arrives here within seconds. Nothing is replaced without your consent.",
          "أعطِ هذا الرمز للشخص الذي يدير اشتراكك، ثم المس «استلام ملف شخصي»: سيصل خلال ثوانٍ. لا يُستبدل شيء دون موافقتك.")
    }
    func relayAsk(_ name: String, _ server: String) -> String {
        q("Ajouter le profil « \(name) » (serveur \(server)) et l'utiliser ?",
          "Add the profile “\(name)” (server \(server)) and use it?",
          "إضافة الملف «\(name)» (الخادم \(server)) واستخدامه؟")
    }
    var relayAskTitle: String { q("Profil reçu", "Profile received", "تم استلام ملف شخصي") }
    var yes: String { q("Oui", "Yes", "نعم") }
    var no: String { q("Non", "No", "لا") }
}
