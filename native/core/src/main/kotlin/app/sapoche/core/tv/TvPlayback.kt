package app.sapoche.core.tv

import app.sapoche.core.InnertubeRefused
import org.schabi.newpipe.extractor.exceptions.ContentNotAvailableException
import org.schabi.newpipe.extractor.exceptions.ContentNotSupportedException
import java.net.ConnectException
import java.net.NoRouteToHostException
import java.net.UnknownHostException

/** Why the TV player shows a message instead of the video. */
enum class TvRefusal { LIVE_NOT_YET, CANNOT_PLAY_HERE, NO_NETWORK }

/** What the TV player makes of a card it is asked to play and of an error on the way. */
object TvPlayback {

    /**
     * The tallest picture the TV player fetches: the display's height, or the person's own ceiling from Settings when
     * that is lower. [stored] 0 (or anything below it) is Auto, the display's height.
     */
    fun ceiling(display: Int, stored: Int): Int = if (stored > 0) minOf(display, stored) else display

    /**
     * The message to show instead of playing a card of [kind] that failed with [error] (null: nothing failed so far),
     * or null when it plays. A live stream is not even resolved in phase 1. The error is looked for along its causes, as
     * the app's stream cache and the player wrap it: YouTube's or NewPipeExtractor's refusal says the video cannot be
     * played, a host that cannot be reached says the network is down, and anything else that stopped the video is told
     * as a video that cannot be played here, as there is nothing more useful to say of it.
     */
    fun refusal(kind: TvKind, error: Throwable?): TvRefusal? {
        if (kind == TvKind.LIVE) return TvRefusal.LIVE_NOT_YET
        if (kind == TvKind.PLAYLIST || kind == TvKind.CHANNEL) return TvRefusal.CANNOT_PLAY_HERE
        if (error == null) return null
        if (causes(error).any(::isOffline)) return TvRefusal.NO_NETWORK
        return TvRefusal.CANNOT_PLAY_HERE
    }

    /**
     * Whether [error] may pass with fresh stream addresses (one expired, or was turned away): not when YouTube or
     * NewPipeExtractor refused the video, nor without a network, where another try ends the same way.
     */
    fun worthRetrying(error: Throwable): Boolean = causes(error).none { isRefused(it) || isOffline(it) }

    private fun causes(error: Throwable) = generateSequence(error) { it.cause }.take(MAX_CAUSES)

    private fun isRefused(error: Throwable) =
        error is InnertubeRefused || error is ContentNotAvailableException || error is ContentNotSupportedException

    private fun isOffline(error: Throwable) =
        error is UnknownHostException || error is ConnectException || error is NoRouteToHostException

    private const val MAX_CAUSES = 8
}
