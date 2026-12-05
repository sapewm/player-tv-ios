// Texts added in v1.3 (FR / EN / AR), kept apart from the generated Strings.swift.

struct Tx {
    /// 0 = français, 1 = English, 2 = العربية
    let i: Int

    init(lang: String) { i = lang == "en" ? 1 : (lang == "ar" ? 2 : 0) }

    private func p(_ fr: String, _ en: String, _ ar: String) -> String { i == 1 ? en : (i == 2 ? ar : fr) }

    // MARK: log
    var logHint: String {
        p("Le journal contient ton serveur, ton identifiant et ton mot de passe : ne l'envoie qu'à quelqu'un de confiance. Il est gardé 3 jours. On le trouve aussi dans l'app Fichiers : Sur mon iPhone (ou iPad) > Player TV > Journal.",
          "The log contains your server, your user name and your password: only send it to someone you trust. It is kept for 3 days. It is also in the Files app: On My iPhone (or iPad) > Player TV > Journal.",
          "يحتوي السجل على خادمك واسم المستخدم وكلمة المرور: لا ترسله إلا لشخص تثق به. يُحتفظ به 3 أيام. تجده أيضاً في تطبيق الملفات: على iPhone (أو iPad) > Player TV > Journal.")
    }

    // MARK: downloads
    var download: String { p("Télécharger", "Download", "تنزيل") }
    var downloadSeason: String { p("Télécharger la saison", "Download the season", "تنزيل الموسم") }
    var downloaded: String { p("Téléchargé", "Downloaded", "تم التنزيل") }
    var downloads: String { p("Téléchargés", "Downloads", "التنزيلات") }
    var downloadsSettings: String { p("Téléchargements", "Downloads", "التنزيلات") }
    var dlSpeed: String { p("Vitesse maximale", "Maximum speed", "السرعة القصوى") }
    var dlUnlimited: String { p("Illimitée", "Unlimited", "غير محدودة") }
    var dlWifiOnly: String { p("Wi-Fi seulement", "Wi-Fi only", "عبر Wi-Fi فقط") }
    var dlSeeAll: String { p("Voir les téléchargements", "See the downloads", "عرض التنزيلات") }
    var dlSettingsHint: String {
        p("Un seul téléchargement à la fois. Avec une vitesse limitée, le téléchargement se fait appli ouverte et l'écran reste allumé. En « Illimitée », iOS le continue même appli fermée. Pendant une lecture, il se met en pause : une seule connexion sur le compte.",
          "One download at a time. With a limited speed, the download runs while the app is open and the screen stays on. With “Unlimited”, iOS carries on even when the app is closed. During playback it pauses: one connection on the account.",
          "تنزيل واحد في كل مرة. مع سرعة محدودة يتم التنزيل والتطبيق مفتوح وتبقى الشاشة مضاءة. مع «غير محدودة» يتابع iOS التنزيل حتى والتطبيق مغلق. أثناء التشغيل يتوقف مؤقتاً: اتصال واحد على الحساب.")
    }
    var dlWhereHint: String {
        p("Les .mp4 vont dans Photos, album « Player TV ». Les autres formats (.mkv…) vont dans Fichiers > Sur mon iPhone > Player TV > Téléchargements : ceux-là sont effacés si tu supprimes l'appli. Supprimer ici supprime aussi le fichier (Photos demande de confirmer).",
          "The .mp4 files go to Photos, album “Player TV”. Other formats (.mkv…) go to Files > On My iPhone > Player TV > Téléchargements: those are erased if you delete the app. Deleting here also deletes the file (Photos asks you to confirm).",
          "ملفات .mp4 تذهب إلى الصور، ألبوم «Player TV». الصيغ الأخرى (.mkv…) تذهب إلى الملفات > على iPhone > Player TV > Téléchargements: وتُمحى إذا حذفت التطبيق. الحذف هنا يحذف الملف أيضاً (الصور تطلب التأكيد).")
    }
    var dlAskTitle: String { p("Télécharger ?", "Download?", "تنزيل؟") }
    func dlAskSize(_ size: String) -> String { p("Taille : \(size).", "Size: \(size).", "الحجم: \(size).") }
    func dlAskTime(_ time: String, _ speed: String) -> String {
        p("Temps estimé : \(time) à \(speed).", "Estimated time: \(time) at \(speed).", "الوقت المقدر: \(time) بسرعة \(speed).")
    }
    var dlAskUnknown: String { p("Taille inconnue (le serveur ne la donne pas).", "Unknown size (the server doesn't say).", "الحجم غير معروف (الخادم لا يذكره).") }
    var dlAskUnlimited: String { p("Vitesse illimitée : la durée dépend de la connexion.", "Unlimited speed: the time depends on the connection.", "سرعة غير محدودة: المدة حسب الاتصال.") }
    var dlAskKeepOpen: String { p("Garde l'appli ouverte pendant le téléchargement (vitesse limitée).", "Keep the app open during the download (limited speed).", "أبقِ التطبيق مفتوحاً أثناء التنزيل (سرعة محدودة).") }
    func dlEpisodes(_ n: Int) -> String { p("\(n) épisode(s)", "\(n) episode(s)", "\(n) حلقة") }
    func dlNoSpace(_ need: String, _ left: String) -> String {
        p("Pas assez de place sur l'appareil : il faut \(need), il reste \(left).",
          "Not enough space on the device: \(need) needed, \(left) left.",
          "لا توجد مساحة كافية: المطلوب \(need) والمتبقي \(left).")
    }
    var dlQueued: String { p("En file d'attente", "Queued", "في قائمة الانتظار") }
    func dlRunning(_ pct: String) -> String { p("Téléchargement… \(pct)", "Downloading… \(pct)", "جارٍ التنزيل… \(pct)") }
    var dlWaitPlayback: String { p("En attente : connexion occupée (lecture en cours)", "Waiting: connection busy (playing)", "في الانتظار: الاتصال مشغول (تشغيل جارٍ)") }
    func dlWaitRefused(_ at: String) -> String {
        p("En attente : connexion occupée ou refusée par le serveur, nouvel essai à \(at)",
          "Waiting: connection busy or refused by the server, next try at \(at)",
          "في الانتظار: الاتصال مشغول أو رفضه الخادم، محاولة جديدة عند \(at)")
    }
    var dlWaitWifi: String { p("En attente du Wi-Fi", "Waiting for Wi-Fi", "في انتظار Wi-Fi") }
    var dlWaitOffline: String { p("En attente du réseau", "Waiting for the network", "في انتظار الشبكة") }
    var dlWaitApp: String { p("En pause : reprend à l'ouverture de l'appli", "Paused: resumes when the app is open", "متوقف: يُستأنف عند فتح التطبيق") }
    var dlSaving: String { p("Enregistrement…", "Saving…", "جارٍ الحفظ…") }
    var dlInPhotos: String { p("Dans Photos (album Player TV)", "In Photos (Player TV album)", "في الصور (ألبوم Player TV)") }
    var dlInPhotosNoAlbum: String { p("Dans Photos", "In Photos", "في الصور") }
    var dlInFiles: String { p("Dans Fichiers > Player TV > Téléchargements", "In Files > Player TV > Téléchargements", "في الملفات > Player TV > Téléchargements") }
    func dlFailed(_ why: String) -> String { p("Échec : \(why)", "Failed: \(why)", "فشل: \(why)") }
    var dlWhySpace: String { p("pas assez de place", "not enough space", "مساحة غير كافية") }
    var dlWhyTries: String { p("le serveur refuse toujours", "the server keeps refusing", "الخادم يرفض باستمرار") }
    var dlWhyGone: String { p("fichier introuvable", "file not found", "الملف غير موجود") }
    var dlWhyError: String { p("erreur", "error", "خطأ") }
    var dlCancel: String { p("Annuler", "Cancel", "إلغاء") }
    var dlDelete: String { p("Supprimer", "Delete", "حذف") }
    var dlRetry: String { p("Réessayer", "Retry", "إعادة المحاولة") }
    var dlEmpty: String {
        p("Aucun téléchargement. Sur la fiche d'un film ou d'une série, touche « Télécharger ».",
          "No downloads. On a film or series page, tap “Download”.",
          "لا توجد تنزيلات. في صفحة فيلم أو مسلسل، اضغط «تنزيل».")
    }
    func dlBanner(_ pct: String) -> String {
        p("Téléchargement \(pct) — garde Player TV ouverte : vitesse limitée, l'écran reste allumé.",
          "Downloading \(pct) — keep Player TV open: limited speed, the screen stays on.",
          "التنزيل \(pct) — أبقِ Player TV مفتوحاً: سرعة محدودة والشاشة تبقى مضاءة.")
    }
    var dlAdded: String { p("Ajouté aux téléchargements (Favoris > Téléchargés)", "Added to the downloads (Favourites > Downloads)", "أضيف إلى التنزيلات (المفضلة > التنزيلات)") }
    var dlCheckingSize: String { p("Calcul de la taille…", "Checking the size…", "جارٍ حساب الحجم…") }
    /// « 12,3 Mo » / « 12.3 MB » / « 1,2 Go ».
    func size(_ bytes: Int64) -> String {
        let mb = Double(bytes) / 1_000_000
        let text = mb >= 1000 ? String(format: "%.1f", mb / 1000) : String(format: mb >= 100 ? "%.0f" : "%.1f", mb)
        let n = i == 1 ? text : text.replacingOccurrences(of: ".", with: ",")
        return n + (mb >= 1000 ? p(" Go", " GB", " غ.ب") : p(" Mo", " MB", " م.ب"))
    }
    /// « 1 Mo/s » / « 1 MB/s ».
    func mbps(_ v: Double) -> String {
        let text = v >= 10 || v == v.rounded() ? String(format: "%.0f", v) : String(format: "%.1f", v)
        return (i == 1 ? text : text.replacingOccurrences(of: ".", with: ",")) + p(" Mo/s", " MB/s", " م.ب/ث")
    }
    /// « 1 h 05 » / « 12 min ».
    func duration(_ secs: Double) -> String {
        let m = Int((secs / 60).rounded(.up))
        return m >= 60 ? String(format: "%d h %02d", m / 60, m % 60) : "\(max(m, 1)) min"
    }
    var favoritesTab: String { p("Favoris", "Favourites", "المفضلة") }

    // MARK: player
    var x2: String { p("▶▶ x2", "▶▶ x2", "▶▶ x2") }
    var rewind2: String { p("◀◀ x2", "◀◀ x2", "◀◀ x2") }
    func reconnecting(_ n: Int, _ max: Int) -> String { p("Reconnexion… (\(n)/\(max))", "Reconnecting… (\(n)/\(max))", "إعادة الاتصال… (\(n)/\(max))") }
    var prevChannel: String { p("Chaîne précédente", "Previous channel", "القناة السابقة") }
    func epgNow(_ title: String, _ from: String, _ to: String) -> String {
        p("En ce moment : \(title) (\(from)–\(to))", "Now: \(title) (\(from)–\(to))", "الآن: \(title) (\(from)–\(to))")
    }
    func epgNext(_ title: String) -> String { p("Ensuite : \(title)", "Next: \(title)", "التالي: \(title)") }
    var sleepTimer: String { p("Minuterie de mise en veille", "Sleep timer", "مؤقت الإيقاف") }
    var sleepOff: String { p("Désactivée", "Off", "متوقف") }
    func sleepMinutes(_ m: Int) -> String { p("\(m) min", "\(m) min", "\(m) د") }
    var sleepEndEpisode: String { p("Fin de l'épisode", "End of the episode", "نهاية الحلقة") }
    var sleepEndMovie: String { p("Fin du film", "End of the film", "نهاية الفيلم") }
    var sleepSoon: String { p("Arrêt dans 1 min", "Stopping in 1 min", "إيقاف بعد دقيقة") }
    var sleepContinue: String { p("Continuer", "Continue", "متابعة") }
    func sleepSet(_ m: Int) -> String { p("Arrêt dans \(m) min", "Stop in \(m) min", "إيقاف بعد \(m) د") }
    var sleepAtEnd: String { p("Arrêt à la fin", "Stop at the end", "إيقاف عند النهاية") }
    var aspect: String { p("Format d'image", "Picture format", "أبعاد الصورة") }
    var aspectFit: String { p("Ajuster", "Fit", "ملاءمة") }
    var aspectFill: String { p("Remplir", "Fill", "ملء") }
    var aspectZoom: String { p("Zoom", "Zoom", "تكبير") }
    var lockScreen: String { p("Verrouiller l'écran", "Lock the screen", "قفل الشاشة") }
    var unlockHint: String { p("Appui long sur le cadenas pour déverrouiller", "Long-press the padlock to unlock", "اضغط مطولاً على القفل لإلغاء القفل") }
    var subsDelay: String { p("Décalage des sous-titres", "Subtitle delay", "تأخير الترجمة") }
    var trailer: String { p("Bande-annonce", "Trailer", "الإعلان") }
    var moreOptions: String { p("Options", "Options", "خيارات") }

    // MARK: subtitles style
    var subsStyle: String { p("Sous-titres", "Subtitles", "الترجمة") }
    var subsSize: String { p("Taille", "Size", "الحجم") }
    var subsSmall: String { p("Petite", "Small", "صغير") }
    var subsNormal: String { p("Normale", "Normal", "عادي") }
    var subsLarge: String { p("Grande", "Large", "كبير") }
    var subsXLarge: String { p("Très grande", "Very large", "كبير جداً") }
    var subsBackground: String { p("Fond", "Background", "الخلفية") }
    var subsBgNone: String { p("Aucun", "None", "بدون") }
    var subsBgShadow: String { p("Ombré", "Shadow", "ظل") }
    var subsBgOpaque: String { p("Opaque", "Opaque", "معتم") }
    var subsStyleHint: String {
        p("Le décalage des sous-titres (±0,5 s) se règle dans le lecteur, pour les vidéos lues par VLC (.mkv, .ts…).",
          "The subtitle delay (±0.5 s) is set in the player, for videos played by VLC (.mkv, .ts…).",
          "يُضبط تأخير الترجمة (±0.5 ث) في المشغل، للفيديوهات التي يشغلها VLC (.mkv و.ts…).")
    }

    // MARK: categories and PIN
    var categoriesSettings: String { p("Catégories", "Categories", "الفئات") }
    var catVisible: String { p("Visible", "Visible", "ظاهرة") }
    var catHidden: String { p("Masquée", "Hidden", "مخفية") }
    var catLocked: String { p("Verrouillée", "Locked", "مقفلة") }
    var catHint: String {
        p("Une catégorie masquée disparaît des listes et de la recherche. Une catégorie verrouillée demande le code PIN, une fois par ouverture de l'appli.",
          "A hidden category disappears from the lists and the search. A locked category asks for the PIN code, once each time the app is opened.",
          "الفئة المخفية تختفي من القوائم والبحث. الفئة المقفلة تطلب الرمز السري مرة واحدة عند كل فتح للتطبيق.")
    }
    func adultFound(_ n: Int) -> String {
        p("\(n) catégorie(s) pour adultes repérée(s) par leur nom (XXX, Adult, Adulte, +18).",
          "\(n) adult categorie(s) found by name (XXX, Adult, +18).",
          "تم العثور على \(n) فئة للبالغين حسب الاسم (XXX، Adult، ‎+18).")
    }
    var adultLock: String { p("Les verrouiller", "Lock them", "قفلها") }
    var pinTitle: String { p("Code PIN", "PIN code", "الرمز السري") }
    var pinCreate: String { p("Choisis un code PIN à 4 chiffres", "Choose a 4-digit PIN code", "اختر رمزاً سرياً من 4 أرقام") }
    var pinConfirm: String { p("Tape-le une deuxième fois", "Type it a second time", "اكتبه مرة ثانية") }
    var pinEnter: String { p("Tape le code PIN", "Type the PIN code", "اكتب الرمز السري") }
    var pinOld: String { p("Tape le code PIN actuel", "Type the current PIN code", "اكتب الرمز السري الحالي") }
    var pinWrong: String { p("Code incorrect", "Wrong code", "رمز خاطئ") }
    var pinMismatch: String { p("Les deux codes sont différents", "The two codes differ", "الرمزان مختلفان") }
    var pinChange: String { p("Modifier le code PIN", "Change the PIN code", "تغيير الرمز السري") }
    var pinSaved: String { p("Code PIN enregistré", "PIN code saved", "تم حفظ الرمز السري") }
    var lockedCategory: String { p("Catégorie verrouillée", "Locked category", "فئة مقفلة") }

    // MARK: series
    var newBadge: String { p("Nouveau", "New", "جديد") }
}
