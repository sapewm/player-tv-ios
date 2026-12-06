// Texts added in v1.5 (FR / EN / AR): the player inside the film and episode pages.

extension Tx {
    private func r(_ fr: String, _ en: String, _ ar: String) -> String { i == 1 ? en : (i == 2 ? ar : fr) }

    var inlineFullscreen: String { r("Plein écran", "Full screen", "ملء الشاشة") }
    var inlineStop: String { r("Arrêter la lecture", "Stop playback", "إيقاف التشغيل") }
    var inlineOptions: String { r("Options de la vidéo", "Video options", "خيارات الفيديو") }
    var inlineInFullscreen: String { r("Lecture en plein écran", "Playing full screen", "التشغيل بملء الشاشة") }
    var inlineHint: String {
        r("Touche la vidéo pour les commandes · double toucher : plein écran",
          "Tap the video for the controls · double tap: full screen",
          "المس الفيديو لإظهار الأزرار · لمستان: ملء الشاشة")
    }
    var inlineVideo: String { r("Vidéo", "Video", "الفيديو") }
    var inlineNowPlaying: String { r("En cours de lecture", "Now playing", "قيد التشغيل") }
}
