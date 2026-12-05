"""Generates App/Sources/Strings.swift from the Android app's Strings.kt (same texts, FR / EN / AR) plus the
iOS-only texts below. Usage: python tools/gen_strings.py <path to Strings.kt>

On iOS every hint uses its touch version (no remote control), and a few texts are rewritten for iOS.
"""
import os
import re
import sys

PAIR = re.compile(r'(\w+)\s*=\s*"((?:[^"\\]|\\.)*)"')

# iOS-only texts: key -> (fr, en, ar)
EXTRA = {
    "all": ("Toutes", "All", "الكل"),
    "allChannels": ("Toutes les chaînes", "All channels", "كل القنوات"),
    "allMovies": ("Tous les films", "All movies", "كل الأفلام"),
    "allSeries": ("Toutes les séries", "All series", "كل المسلسلات"),
    "ambiance": ("Ambiance", "Look", "المظهر"),
    "ambAuto": ("Automatique (selon l'heure)", "Automatic (time of day)", "تلقائي (حسب الوقت)"),
    "ambDay": ("Jour", "Day", "نهار"),
    "ambEvening": ("Soirée", "Evening", "مساء"),
    "ambNight": ("Nuit", "Night", "ليل"),
    "resumeAt": ("Reprendre à %@", "Resume at %@", "استئناف عند %@"),
    "playFromStart": ("Lire depuis le début", "Play from the start", "تشغيل من البداية"),
    "season": ("Saison %@", "Season %@", "الموسم %@"),
    "episodes": ("Épisodes", "Episodes", "الحلقات"),
    "addFav": ("Ajouter aux favoris", "Add to favourites", "إضافة إلى المفضلة"),
    "removeFav": ("Retirer des favoris", "Remove from favourites", "إزالة من المفضلة"),
    "noResults": ("Aucun résultat.", "No results.", "لا توجد نتائج."),
    "status": ("État", "Status", "الحالة"),
    "expires": ("Expire le", "Expires", "ينتهي في"),
    "connections": ("Connexions simultanées", "Simultaneous connections", "الاتصالات المتزامنة"),
    "never": ("Jamais", "Never", "أبداً"),
    "logTitle": ("Journal de l'appli", "App log", "سجل التطبيق"),
    "logHint": ("Le journal contient ton serveur, ton identifiant et ton mot de passe : ne l'envoie qu'à quelqu'un de confiance. Il est gardé 3 jours. On le trouve aussi dans l'app Fichiers : Sur mon iPhone (ou iPad) > Player TV > Journal.",
                "The log contains your server, your user name and your password: only send it to someone you trust. It is kept for 3 days. It is also in the Files app: On My iPhone (or iPad) > Player TV > Journal.",
                "يحتوي السجل على خادمك واسم المستخدم وكلمة المرور: لا ترسله إلا لشخص تثق به. يُحتفظ به 3 أيام. تجده أيضاً في تطبيق الملفات: على iPhone (أو iPad) > Player TV > Journal."),
    "shareLog": ("Partager le journal", "Share the log", "مشاركة السجل"),
    "playbackError": ("Lecture impossible.", "Can't play this video.", "تعذر التشغيل."),
    "playbackErrorHint": ("Le serveur ne répond pas ou le format n'est pas pris en charge.",
                          "The server doesn't answer or the format isn't supported.",
                          "الخادم لا يستجيب أو الصيغة غير مدعومة."),
    "pip": ("Image dans l'image", "Picture in picture", "صورة داخل صورة"),
    "endingLength": ("Générique de fin (épisode suivant)", "End credits (next episode)", "شارة النهاية (الحلقة التالية)"),
    "seconds": ("%@ s", "%@ s", "%@ ث"),
    "engine": ("Lecteur vidéo", "Video engine", "محرك الفيديو"),
    "restartHintIOS": ("« Redémarrer la connexion » coupe tous les échanges avec le serveur, vide les listes en mémoire et les recharge, comme au démarrage. Utile si une vidéo ne se lance plus ou reste bloquée.",
                       "“Restart the connection” drops every exchange with the server, empties the lists in memory and loads them again, as at start-up. Useful if a video no longer starts or stays stuck.",
                       "«إعادة تشغيل الاتصال» يقطع كل الاتصالات بالخادم ويفرغ القوائم من الذاكرة ثم يعيد تحميلها كما عند البدء. مفيد إذا لم يعد الفيديو يبدأ أو بقي عالقاً."),
    "refreshHintIOS": ("Les listes restent sur l'iPhone ou l'iPad pour un démarrage immédiat et sont remises à jour toutes les 6 h. Ce bouton les recharge tout de suite.",
                       "The lists stay on the iPhone or iPad for an instant start and are updated every 6 h. This button reloads them now.",
                       "تبقى القوائم محفوظة على الجهاز لبدء فوري وتُحدَّث كل 6 ساعات. هذا الزر يعيد تحميلها فوراً."),
    "updatedAt": ("Listes du %@", "Lists from %@", "قوائم %@"),
    "downloadingPct": ("Téléchargement… %@ %%", "Downloading… %@ %%", "جارٍ التنزيل… %@ %%"),
    "active": ("Actif", "Active", "نشط"),
    "useServer": ("Utiliser", "Use", "استخدام"),
    "playback": ("Lecture", "Playback", "التشغيل"),
    "openSeries": ("Ouvrir la série", "Open the series", "فتح المسلسل"),
    "channels": ("Chaînes", "Channels", "القنوات"),
    "edit": ("Modifier", "Edit", "تعديل"),
    "done": ("OK", "Done", "تم"),
    "mainTabs": ("Navigation", "Navigation", "التنقل"),
    "searchIn": ("Rechercher dans %@", "Search in %@", "البحث في %@"),
    "minutesShort": ("%@ min", "%@ min", "%@ د"),
    "live10Back": ("Reculer de 10 s", "Back 10 s", "رجوع 10 ث"),
    "live10Fwd": ("Avancer de 10 s", "Forward 10 s", "تقديم 10 ث"),
    "pause": ("Pause", "Pause", "إيقاف مؤقت"),
    "accountExpired": ("Abonnement expiré.", "Subscription expired.", "انتهى الاشتراك."),
    "favRemoveHintIOS": ("Pour retirer un favori : fais glisser la ligne vers la gauche, ou touche « Modifier ».",
                         "To remove a favourite: swipe the row to the left, or tap “Edit”.",
                         "لإزالة عنصر من المفضلة: اسحب السطر إلى اليسار أو اضغط «تعديل»."),
    "filterCategories": ("Filtrer les catégories", "Filter categories", "تصفية الفئات"),
    "favLongPress": ("Appui long sur une chaîne, un film ou une série pour l'ajouter aux favoris.",
                     "Long-press a channel, film or series to add it to favourites.",
                     "اضغط مطولاً على قناة أو فيلم أو مسلسل لإضافته إلى المفضلة."),
}

# Base texts replaced by their iOS / touch version.
OVERRIDES = {
    "favHint": "favHintTouch", "previewHint": "previewHintTouch", "pickEpisode": "pickEpisodeTouch",
    "favRemoveHint": "favRemoveHintTouch", "refreshHint": "refreshHintIOS", "restartHint": "restartHintIOS",
}


def kotlin_to_swift(v):
    # Kotlin %s -> Swift %@ (String(format:) with String arguments); \$ -> $.
    return v.replace("%s", "%@").replace("\\$", "$")


def swift_literal(v):
    return '"' + v.replace("\\", "\\\\").replace('"', '\\"').replace(chr(10), "\\n") + '"'


def block(text, name):
    start = text.index(f"val {name} = S(")
    end = text.index("\n)", start)
    return dict(PAIR.findall(text[start:end]))


def main():
    kt = open(sys.argv[1], encoding="utf-8").read()
    langs = {"fr": block(kt, "FR"), "en": block(kt, "EN"), "ar": block(kt, "AR")}
    for i, code in enumerate(("fr", "en", "ar")):
        for k, vals in EXTRA.items():
            langs[code][k] = vals[i]
        for k, src in OVERRIDES.items():
            langs[code][k] = langs[code][src]
    keys = sorted(set(langs["fr"]) & set(langs["en"]) & set(langs["ar"]))
    out = ["// Generated by tools/gen_strings.py from the Android app's texts. Do not edit by hand.", "",
           "struct Strings {"]
    out += [f"    let {k}: String" for k in keys]
    out.append("")
    for code in ("fr", "en", "ar"):
        out.append(f"    static let {code} = Strings(")
        rows = []
        for k in keys:
            raw = langs[code][k]
            # Android values are Kotlin literals (escapes kept as written); decode \" and \\n only.
            val = raw.replace('\\"', '"').replace("\\n", "\n")
            if k not in EXTRA:
                val = kotlin_to_swift(val)
            rows.append(f"        {k}: {swift_literal(val)}")
        out.append(",\n".join(rows))
        out.append("    )")
    out.append("}")
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "App", "Sources", "Strings.swift")
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    print(f"{len(keys)} keys written")


if __name__ == "__main__":
    main()
