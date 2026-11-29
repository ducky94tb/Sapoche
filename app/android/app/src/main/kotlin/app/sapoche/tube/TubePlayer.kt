package app.sapoche.tube

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.view.Surface
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import app.sapoche.EventLog
import app.sapoche.PictureDecoders
import app.sapoche.PictureTrackSelector
import app.sapoche.SapocheApp
import app.sapoche.SapocheMediaSourceFactory
import app.sapoche.ThroughputLogger
import app.sapoche.core.VideoPicker
import app.sapoche.core.tv.TvKind
import app.sapoche.core.tv.TvPlayback
import app.sapoche.tv.TvTexts
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * The video player of the phone's YouTube mode: an [ExoPlayer] built from the TV player's parts (the stream cache's DASH
 * manifest, the picture selector, the load control), drawing into the [Surface] Flutter shows as a texture. Its state goes
 * to [onState] as a map (see [state]): on every change, and every half second while it plays.
 *
 * A video YouTube gives no streams for (made for kids) is not played here: the state says `embed`, and the screen opens
 * YouTube's embedded player for it. Everything runs on the main thread.
 */
@androidx.annotation.OptIn(UnstableApi::class)
class TubePlayer(
    private val context: Context,
    private val onState: (Map<String, Any?>) -> Unit,
) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val main = Handler(Looper.getMainLooper())

    private var player: ExoPlayer? = null
    private var surface: Surface? = null
    private var loadJob: Job? = null
    private var videoId: String? = null
    private var kind = TvKind.VIDEO
    private var error: String? = null
    private var embed = false
    private var retries = 0

    /** The tallest picture fetched: the screen's short side, or the ceiling chosen in the mode's Settings when lower. */
    @Volatile
    private var ceiling = VideoPicker.H264_MAX_HEIGHT

    private val tick = object : Runnable {
        override fun run() {
            emit()
            if (player?.isPlaying == true) main.postDelayed(this, TICK_MS)
        }
    }

    /** Where the picture goes; null takes it away (the texture is gone). */
    fun setSurface(target: Surface?) {
        surface = target
        player?.setVideoSurface(target)
    }

    /** Plays [id] (a card of [kindName]) from [startMs], in place of what played. */
    fun open(id: String, kindName: String, startMs: Long, screenShortSide: Int, storedCeiling: Int) {
        videoId = id
        kind = runCatching { TvKind.valueOf(kindName.uppercase()) }.getOrDefault(TvKind.VIDEO)
        error = null
        embed = false
        retries = 0
        ceiling = TvPlayback.ceiling(screenShortSide.coerceAtLeast(240), storedCeiling)
        pauseMusic()
        val p = player ?: build().also { player = it }
        p.stop()
        p.clearMediaItems()
        p.playWhenReady = true
        load(startMs)
    }

    fun play() {
        val p = player ?: return
        if (p.playbackState == Player.STATE_ENDED) p.seekTo(0)
        pauseMusic()
        p.play()
    }

    fun pause() {
        player?.pause()
    }

    /** Pause or play, as the small window's button asks. */
    fun toggle() {
        val p = player ?: return
        if (p.playWhenReady && p.playbackState != Player.STATE_ENDED) pause() else play()
    }

    fun seekTo(ms: Long) {
        val p = player ?: return
        val duration = p.duration
        p.seekTo(if (duration != C.TIME_UNSET && duration > 0) ms.coerceIn(0, duration) else ms.coerceAtLeast(0))
        emit()
    }

    /** Stops and lets the player go; the texture stays for the next video. */
    fun stop() {
        loadJob?.cancel()
        main.removeCallbacks(tick)
        player?.release()
        player = null
        videoId = null
        emit()
    }

    fun dispose() {
        stop()
        scope.cancel()
    }

    private fun load(startMs: Long) {
        val p = player ?: return
        val id = videoId ?: return
        loadJob?.cancel()
        emit(buffering = true)
        loadJob = scope.launch {
            try {
                withContext(Dispatchers.IO) {
                    SapocheApp.streams.videoManifest(id, ceiling, SapocheApp.pictureBudgetKbps(), PictureDecoders::decodable)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                EventLog.w("tube", "$id cannot be played here: ${e.javaClass.simpleName}: ${e.message}")
                fail(e)
                return@launch
            }
            p.setMediaItem(MediaItem.Builder().setMediaId(id).setUri(SapocheMediaSourceFactory.uri(id, withVideo = true)).build(), startMs)
            p.prepare()
        }
    }

    /** The video is not played here: YouTube's embedded player takes it, or the reason shows. */
    private fun fail(e: Throwable) {
        player?.stop()
        if (TvPlayback.embeds(kind, e)) {
            EventLog.d("tube", "$videoId handed to the embedded player")
            embed = true
        } else {
            error = TvTexts.refusal(TvPlayback.refusal(kind, e) ?: app.sapoche.core.tv.TvRefusal.CANNOT_PLAY_HERE)
        }
        emit()
    }

    private fun build(): ExoPlayer {
        val http = SapocheApp.mediaData.httpFactory(ThroughputLogger())
        val data = SapocheApp.mediaData.playerFactory(http) { id ->
            SapocheApp.streams.videoManifest(id, ceiling, SapocheApp.pictureBudgetKbps(), PictureDecoders::decodable).toByteArray()
        }
        val pictures = PictureTrackSelector(context, { ceiling }, SapocheApp::pictureBudgetKbps, { false })
        val loadControl = DefaultLoadControl.Builder()
            .setBufferDurationsMs(20_000, 60_000, 2_500, 5_000)
            .setTargetBufferBytes(TARGET_BUFFER_BYTES)
            .build()
        val p = ExoPlayer.Builder(context, DefaultRenderersFactory(context).setEnableDecoderFallback(true))
            .setTrackSelector(pictures)
            .setMediaSourceFactory(SapocheMediaSourceFactory.forPlayer(data))
            .setLoadControl(loadControl)
            .setAudioAttributes(
                AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build(),
                /* handleAudioFocus = */ true,
            )
            .setHandleAudioBecomingNoisy(true)
            .build()
        p.setVideoSurface(surface)
        p.addListener(Events())
        return p
    }

    private inner class Events : Player.Listener {
        override fun onPlaybackStateChanged(playbackState: Int) = emit()

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            main.removeCallbacks(tick)
            if (isPlaying) tick.run() else emit()
        }

        override fun onVideoSizeChanged(videoSize: VideoSize) = emit()

        override fun onPlayerError(e: PlaybackException) {
            val p = player ?: return
            EventLog.e("tube", "$videoId error ${e.errorCodeName} cause=${e.cause?.javaClass?.simpleName}: ${e.cause?.message}")
            if (TvPlayback.worthRetrying(e) && retries < MAX_RETRIES) {
                // Most often an address that expired or was turned away: resolve again and go on from here
                retries++
                videoId?.let(SapocheApp.streams::invalidate)
                load(p.currentPosition)
            } else {
                fail(e)
            }
        }
    }

    /** The music stops for the video, through the same pause as the notification's. */
    private fun pauseMusic() {
        val group = SapocheApp.group.value ?: return
        if (group.playerInfo().playing) group.pauseFromOutside()
    }

    private fun emit(buffering: Boolean = false) = onState(state(buffering))

    /**
     * `videoId`, `playing` (it plays or will once it has enough), `buffering`, `ended`, `positionMs`, `durationMs` (0 while
     * unknown), `bufferedMs`, `width` and `height` of the picture (0 before the first), `error` (the reason it does not
     * play, for the screen) and `embed` (YouTube's embedded player is to play it).
     */
    private fun state(buffering: Boolean): Map<String, Any?> {
        val p = player
        val duration = p?.duration?.takeIf { it != C.TIME_UNSET && it > 0 } ?: 0L
        return mapOf(
            "videoId" to videoId,
            "playing" to (p != null && p.playWhenReady && p.playbackState != Player.STATE_ENDED && error == null && !embed),
            "buffering" to (buffering || p?.playbackState == Player.STATE_BUFFERING),
            "ended" to (p?.playbackState == Player.STATE_ENDED),
            "positionMs" to (p?.currentPosition?.coerceAtLeast(0) ?: 0L),
            "durationMs" to duration,
            "bufferedMs" to (p?.bufferedPosition?.coerceAtLeast(0) ?: 0L),
            "width" to (p?.videoSize?.width ?: 0),
            "height" to (p?.videoSize?.height ?: 0),
            "error" to error,
            "embed" to embed,
        )
    }

    private companion object {
        const val TICK_MS = 500L
        const val MAX_RETRIES = 2
        const val TARGET_BUFFER_BYTES = 64 * 1024 * 1024
    }
}
