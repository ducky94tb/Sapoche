package app.sapoche.core.tv

import app.sapoche.core.InnertubeRefused
import app.sapoche.core.VideoPicker
import java.net.ConnectException
import java.net.NoRouteToHostException
import java.net.UnknownHostException
import org.schabi.newpipe.extractor.exceptions.ContentNotAvailableException
import org.schabi.newpipe.extractor.exceptions.ContentNotSupportedException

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
     * Whether a video of [kind] that could not be played here because of [error] is handed to YouTube's embedded player
     * ([TvEmbed]) instead of a message: a video or a short whose streams YouTube would not give (made for kids) or that
     * failed otherwise, but not without a network, where the embedded player fails too. A live stream, a playlist or a
     * channel is not a video to play.
     */
    fun embeds(kind: TvKind, error: Throwable?): Boolean =
        (kind == TvKind.VIDEO || kind == TvKind.SHORT) && (error == null || causes(error).none(::isOffline))

    /**
     * Whether [error] may pass with fresh stream addresses (one expired, or was turned away): not when YouTube or
     * NewPipeExtractor refused the video, nor without a network, where another try ends the same way.
     */
    fun worthRetrying(error: Throwable): Boolean = causes(error).none { isRefused(it) || isOffline(it) }

    /**
     * Whether a player error is answered by playing on without HDR: a decoder error (Media3's 4000s error codes) while an
     * HDR stream plays and HDR is still on. It happens once: after it HDR stays off for the player. A TV that lists HDR
     * for its display may still fail to decode it, and the video is better in SDR than refused.
     */
    fun dropHdr(errorCode: Int, playingHdr: Boolean, hdrOn: Boolean): Boolean =
        hdrOn && playingHdr && errorCode in DECODER_ERRORS

    /**
     * The tallest picture to try next after the decoder failed (Media3's 4000s error codes) on a picture [failedHeight]
     * tall, among the [heights] the video has; null when the error is not the decoder's or there is nothing lower. Above
     * 1080p it goes straight to 1080p, where the picture is H.264 that every TV decodes in hardware (see VideoPicker);
     * from there one height lower each time. A TV that says it decodes 4K VP9 and then cannot is better served in 1080p
     * than told the video cannot be played.
     */
    fun stepDown(errorCode: Int, failedHeight: Int, heights: List<Int>): Int? {
        if (errorCode !in DECODER_ERRORS) return null
        val lower = heights.filter { it < failedHeight }
        return lower.filter { it <= VideoPicker.H264_MAX_HEIGHT }.maxOrNull() ?: lower.maxOrNull()
    }

    /**
     * Whether a failing format of [sampleMimeType] is the picture. Media3's decoder errors come from the audio renderer too,
     * and only the picture's step it down (see [stepDown]) or drop HDR ([dropHdr]).
     */
    fun isPicture(sampleMimeType: String?): Boolean = sampleMimeType?.startsWith("video/") == true

    private fun causes(error: Throwable) = generateSequence(error) { it.cause }.take(MAX_CAUSES)

    private fun isRefused(error: Throwable) =
        error is InnertubeRefused || error is ContentNotAvailableException || error is ContentNotSupportedException

    private fun isOffline(error: Throwable) =
        error is UnknownHostException || error is ConnectException || error is NoRouteToHostException

    private const val MAX_CAUSES = 8

    /** Media3's `PlaybackException.ERROR_CODE_DECODER_INIT_FAILED` (4001) to `DECODING_RESOURCES_RECLAIMED` (4006). */
    private val DECODER_ERRORS = 4000..4999
}

/**
 * Whether the TV player's screen is started (between its onStart and onStop), and the video asked for while it was not.
 * Nothing plays while the screen is stopped: a video asked for then (what plays next, once YouTube answered after the
 * person left) is kept, and plays when the screen starts again, in place of the one that was let go.
 */
class TvForeground<T> {
    private var started = false
    private var waiting: T? = null

    /** The screen started: answers the video kept for it, if one was asked for while it was stopped (once). */
    fun start(): T? {
        started = true
        return waiting.also { waiting = null }
    }

    fun stop() {
        started = false
    }

    /** Whether [video] may play now; when not, it is kept for the next [start]. */
    fun mayPlay(video: T): Boolean {
        if (started) return true
        waiting = video
        return false
    }
}
