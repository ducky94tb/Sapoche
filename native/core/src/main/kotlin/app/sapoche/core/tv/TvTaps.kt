package app.sapoche.core.tv

/** Where on the picture a touch fell: its left third, the middle or the right third. */
enum class TvSide { LEFT, MIDDLE, RIGHT }

/** What touches on the picture and the progress bar mean, apart from the views that see them. */
object TvTouch {
    /** The side of a picture [width] wide that [x] falls in; the middle when there is no width. */
    fun side(x: Float, width: Float): TvSide = when {
        width <= 0f -> TvSide.MIDDLE
        x < width / 3 -> TvSide.LEFT
        x > width * 2 / 3 -> TvSide.RIGHT
        else -> TvSide.MIDDLE
    }

    /** The point of a video [durationMs] long that a touch at [x] on a bar [width] wide stands for, kept inside it. */
    fun position(x: Float, width: Float, durationMs: Long): Long {
        if (width <= 0f || durationMs <= 0) return 0
        return ((x / width).coerceIn(0f, 1f) * durationMs).toLong()
    }
}

/** What a tap that just ended does: an action now, or nothing until [TvTaps.singleTap] says whether it stayed single. */
sealed interface TvTap {
    /** [streakMs]: how far the taps in a row have seeked so far, for the label on that side (0 when not seeking). */
    data class Do(val action: TvAction, val streakMs: Long) : TvTap

    data object Wait : TvTap
}

/**
 * Taps on the picture, told one at a time as they end ([up]). One tap alone is a single tap (the controls); two quick ones
 * are a double tap: on the left or right third they seek 10 s back or forward, in the middle they pause or play. After
 * a double tap on a side, every further tap there within [STREAK_MS] of the last seeks 10 s more, as the person keeps
 * tapping to go further.
 */
class TvTaps {
    private var pending: TvSide? = null
    private var pendingAtMs = 0L
    private var streakSide: TvSide? = null
    private var streakLastMs = 0L
    private var streakMs = 0L

    fun up(side: TvSide, nowMs: Long): TvTap {
        val streak = streakSide
        if (streak != null && streak == side && nowMs - streakLastMs <= STREAK_MS) {
            streakLastMs = nowMs
            streakMs += SEEK_MS
            return TvTap.Do(TvAction.SeekBy(seek(side)), streakMs)
        }
        streakSide = null
        if (pending != null && nowMs - pendingAtMs <= DOUBLE_TAP_MS) {
            pending = null
            if (side == TvSide.MIDDLE) return TvTap.Do(TvAction.TogglePlay, 0)
            streakSide = side
            streakLastMs = nowMs
            streakMs = SEEK_MS
            return TvTap.Do(TvAction.SeekBy(seek(side)), streakMs)
        }
        pending = side
        pendingAtMs = nowMs
        return TvTap.Wait
    }

    /** Asked [DOUBLE_TAP_MS] after a [TvTap.Wait]: true once when that tap stayed alone. */
    fun singleTap(nowMs: Long): Boolean {
        if (pending == null || nowMs - pendingAtMs < DOUBLE_TAP_MS) return false
        pending = null
        return true
    }

    private fun seek(side: TvSide) = if (side == TvSide.LEFT) -SEEK_MS else SEEK_MS

    companion object {
        const val SEEK_MS = 10_000L
        /** How soon the second tap of a double tap comes; Android's own double-tap timeout. */
        const val DOUBLE_TAP_MS = 300L
        const val STREAK_MS = 700L
    }
}
