package app.sapoche.tv

import app.sapoche.SapocheApp
import app.sapoche.core.tv.TvRefusal

/** The texts the TV's native screens show, in the language the app is set to: English, or Vietnamese. */
object TvTexts {
    fun t(en: String, vi: String): String = if (SapocheApp.language.value == "vi") vi else en

    fun refusal(refusal: TvRefusal): String = when (refusal) {
        TvRefusal.LIVE_NOT_YET -> t("Live streams can't be played yet.", "Chưa phát được video trực tiếp.")
        TvRefusal.CANNOT_PLAY_HERE -> t("This video can't be played here.", "Video này không phát được ở đây.")
        TvRefusal.NO_NETWORK -> t("No connection. Check the network and try again.", "Không có kết nối. Hãy kiểm tra mạng rồi thử lại.")
    }

    val paused get() = t("Paused", "Đang tạm dừng")

    /** Under the time of a video played in YouTube's embedded player: why it looks, and may have ads, like YouTube. */
    val embedded get() = t("In YouTube's player", "Phát bằng trình phát của YouTube")

    val play get() = t("Play", "Phát")
    val pause get() = t("Pause", "Tạm dừng")
    val captions get() = t("Captions", "Phụ đề")
    val quality get() = t("Quality", "Chất lượng")
    val speed get() = t("Speed", "Tốc độ")
    val startOver get() = t("Start over", "Xem từ đầu")
    val next get() = t("Next", "Tiếp theo")

    /** How far taps in a row seeked: "+30 s", "-10 s". */
    fun seekBy(ms: Long): String {
        val seconds = kotlin.math.abs(ms) / 1000
        val sign = if (ms < 0) "-" else "+"
        return t("$sign$seconds s", "$sign$seconds giây")
    }
    val off get() = t("Off", "Tắt")
    val normalSpeed get() = t("Normal", "Bình thường")

    fun auto(height: Int?): String = t("Auto", "Tự động") + (height?.let { " (${it}p)" } ?: "")

    fun upNextIn(seconds: Int): String = t("Up next in $seconds", "Tiếp theo sau $seconds")

    val upNextHint get() = t("OK to play now · Back to stay", "OK để xem ngay · Quay lại để ở lại")
}
