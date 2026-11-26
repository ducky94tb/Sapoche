package app.sapoche.core.tv

/** A key of the TV remote, as the native player sees it. */
enum class TvKey { OK, LEFT, RIGHT, UP, DOWN, BACK, PLAY_PAUSE, PLAY, PAUSE, FAST_FORWARD, REWIND, NEXT }

/** What is on screen above the video. */
enum class TvLayer { PICTURE, CONTROLS, MENU }

/** What the player does in answer to a key. */
sealed interface TvAction {
    data object TogglePlay : TvAction
    data object Play : TvAction
    data object Pause : TvAction
    data class SeekBy(val ms: Long) : TvAction
    data class Show(val layer: TvLayer) : TvAction
    data object Leave : TvAction
    data object PlayNext : TvAction
    data object PassToControls : TvAction

    /** Nothing happens: a key that must not act again while it is held. */
    data object Ignore : TvAction
}

object TvRemote {
    const val SEEK_MS = 10_000L

    /** The action for [key] pressed while [layer] is on screen, [repeatCount] being how often it has auto-repeated. */
    fun action(key: TvKey, layer: TvLayer, repeatCount: Int): TvAction {
        // Back acts once per press: held (or repeated by a remote on its own) it would step out of the player
        if (key == TvKey.BACK && repeatCount > 0) return TvAction.Ignore
        when (key) {
            TvKey.PLAY -> return TvAction.Play
            TvKey.PAUSE -> return TvAction.Pause
            TvKey.PLAY_PAUSE -> return TvAction.TogglePlay
            TvKey.NEXT -> return TvAction.PlayNext
            TvKey.FAST_FORWARD -> return TvAction.SeekBy(seekStep(repeatCount))
            TvKey.REWIND -> return TvAction.SeekBy(-seekStep(repeatCount))
            else -> Unit
        }
        return when (layer) {
            TvLayer.PICTURE -> when (key) {
                TvKey.OK -> TvAction.TogglePlay
                TvKey.LEFT -> TvAction.SeekBy(-seekStep(repeatCount))
                TvKey.RIGHT -> TvAction.SeekBy(seekStep(repeatCount))
                TvKey.UP, TvKey.DOWN -> TvAction.Show(TvLayer.CONTROLS)
                TvKey.BACK -> TvAction.Leave
                else -> TvAction.PassToControls
            }
            TvLayer.CONTROLS -> when (key) {
                TvKey.BACK -> TvAction.Show(TvLayer.PICTURE)
                else -> TvAction.PassToControls
            }
            TvLayer.MENU -> when (key) {
                TvKey.BACK -> TvAction.Show(TvLayer.CONTROLS)
                else -> TvAction.PassToControls
            }
        }
    }

    /** Seek distance for a held key: 10 s for the first three repeats, then 20, 30, and 60 s. */
    fun seekStep(repeatCount: Int): Long = when {
        repeatCount <= 2 -> 10_000L
        repeatCount == 3 -> 20_000L
        repeatCount == 4 -> 30_000L
        else -> 60_000L
    }
}
