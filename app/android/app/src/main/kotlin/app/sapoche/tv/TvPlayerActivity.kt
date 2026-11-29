package app.sapoche.tv

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.StateListDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.RelativeSizeSpan
import android.view.Display
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.TextView
import android.window.OnBackInvokedDispatcher
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DecoderReuseEvaluation
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlaybackException
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.source.LoadEventInfo
import androidx.media3.exoplayer.source.MediaLoadData
import androidx.media3.ui.PlayerView
import app.sapoche.EventLog
import app.sapoche.PictureDecoders
import app.sapoche.PictureTrackSelector
import app.sapoche.R
import app.sapoche.SapocheApp
import app.sapoche.SapocheMediaSourceFactory
import app.sapoche.ThroughputLogger
import app.sapoche.core.CaptionTrack
import app.sapoche.core.VideoLevels
import app.sapoche.core.VideoPicker
import app.sapoche.core.tv.TvAction
import app.sapoche.core.tv.TvBackPairs
import app.sapoche.core.tv.TvCard
import app.sapoche.core.tv.TvForeground
import app.sapoche.core.tv.TvKey
import app.sapoche.core.tv.TvKind
import app.sapoche.core.tv.TvLayer
import app.sapoche.core.tv.TvPlayback
import app.sapoche.core.tv.TvRefusal
import app.sapoche.core.tv.TvRemote
import app.sapoche.core.tv.TvSide
import app.sapoche.core.tv.TvTap
import app.sapoche.core.tv.TvTaps
import app.sapoche.core.tv.TvTouch
import java.io.IOException
import kotlin.math.abs
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** The card the TV's player is opened with, carried as the extras of its intent. [kind] is a [TvKind] name. */
data class TvCardArgs(val videoId: String, val kind: String, val title: String, val channel: String?)

/**
 * The TV's full-screen player. A video plays here on its own: an [ExoPlayer] of this activity, built from the music
 * player's parts (its data sources, media sources and load error policy) but not the music player, its queue, its
 * listening history or its media session. The picture is drawn on a SurfaceView, so HDR and 4K reach the display as they
 * are, with the streams [VideoPicker] picks for the display's height and HDR.
 *
 * Keys go through [TvRemote]: the picture alone ([TvLayer.PICTURE]), the controls ([TvLayer.CONTROLS]: progress, time
 * and buttons, hidden after a while without a key) or the choices of a button ([TvLayer.MENU]). When the video ends the
 * first video YouTube puts beside it plays after a countdown. The activity finishes with the id of the last video
 * played as [RESULT_VIDEO_ID], for the screen behind it to put the focus on.
 */
@androidx.annotation.OptIn(UnstableApi::class)
class TvPlayerActivity : Activity() {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val main = Handler(Looper.getMainLooper())

    private lateinit var picture: PlayerView
    private lateinit var loading: View
    private lateinit var message: TextView
    private lateinit var top: View
    private lateinit var bottom: View
    private lateinit var titleView: TextView
    private lateinit var channelView: TextView
    private lateinit var progress: ProgressBar
    private lateinit var time: TextView
    private lateinit var buttons: LinearLayout
    private lateinit var playPause: TextView
    private lateinit var nextButton: TextView
    private lateinit var seekLeft: TextView
    private lateinit var seekRight: TextView
    private lateinit var captionsButton: TextView
    private lateinit var qualityButton: TextView
    private lateinit var speedButton: TextView
    private lateinit var startOver: TextView
    private lateinit var menuScroll: ScrollView
    private lateinit var menu: LinearLayout
    private lateinit var upNextCard: View
    private lateinit var upNextLabel: TextView
    private lateinit var upNextTitle: TextView

    private lateinit var card: TvCardArgs
    private var kind = TvKind.VIDEO
    private var player: ExoPlayer? = null
    private var layer = TvLayer.PICTURE
    private var refusal: TvRefusal? = null

    /** The display's height and whether it shows HDR: read once, before any player reads them on its own threads. */
    @Volatile
    private var displayHeight = VideoPicker.H264_MAX_HEIGHT

    @Volatile
    private var displayHdr = false

    /** The tallest picture allowed: the display's height, or the ceiling chosen in Settings when that is lower. */
    @Volatile
    private var limit = VideoPicker.H264_MAX_HEIGHT

    /** The tallest picture to play now: the height chosen in the Quality menu, else the display's. */
    @Volatile
    private var ceiling = VideoPicker.H264_MAX_HEIGHT
    private var chosenHeight: Int? = null

    private var heights: List<Int> = emptyList()
    private var captions: List<CaptionTrack> = emptyList()
    private var caption: CaptionTrack? = null

    private var loadJob: Job? = null
    private var next: Deferred<TvCard?>? = null
    private var upNext: TvCard? = null
    private var countdown = 0

    /** Where to go on from when the activity is back in front, as the player is let go while it is not. */
    private var resumeAtMs = 0L
    private var retries = 0
    private var lastErrorAtMs = -RETRY_WINDOW_MS

    /** Nothing plays while the activity is stopped: a video asked for then waits for it to start again. */
    private val foreground = TvForeground<Pair<TvCardArgs, Long>>()

    /** One Back press can come both as a key and through the back callback: it is acted on once. */
    private val backPairs = TvBackPairs()

    /** Whether the captions of the video now playing were dropped because they would not load; the choice stays remembered. */
    private var captionsDroppedFor: String? = null
    private var captionLoadFailed = false

    /** Keys whose press went to the views (focus, click), so that their release goes there too. */
    private val passedDown = mutableSetOf<Int>()

    /** The button whose choices the menu shows, to put the focus back on. */
    private var opener: View? = null

    private val hide = Runnable { setLayer(TvLayer.PICTURE) }
    private val tick = object : Runnable {
        override fun run() {
            showProgress()
            main.postDelayed(this, PROGRESS_EVERY_MS)
        }
    }
    private val countdownTick = object : Runnable {
        override fun run() {
            countdown--
            if (countdown <= 0) {
                playUpNext()
                return
            }
            upNextLabel.text = TvTexts.upNextIn(countdown)
            main.postDelayed(this, 1_000)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        card = argsOf(intent) ?: run {
            EventLog.w("tv", "player closed at once: no video id in the intent")
            finish()
            return
        }
        setContentView(R.layout.tv_player)
        bindViews()
        readDisplay()
        limit = TvPlayback.ceiling(displayHeight, getSharedPreferences("sapoche", MODE_PRIVATE).getInt(TvBridge.CEILING_PREF, 0))
        ceiling = limit
        styleViews()
        showCard()
        // With predictive back (the default for apps made for Android 16) Back also comes here, as well as to
        // dispatchKeyEvent: a press that came both ways is taken once (see TvBackPairs), and a Back that came as no key is
        if (Build.VERSION.SDK_INT >= 33) {
            onBackInvokedDispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT) {
                val twin = backPairs.isTwin(TvBackPairs.Way.CALLBACK, SystemClock.uptimeMillis())
                EventLog.d("tv", "${card.videoId} back callback" + if (twin) ", the key already took this press" else "")
                if (!twin) handle(TvKey.BACK, 0)
            }
        }
    }

    override fun onStart() {
        super.onStart()
        val waiting = foreground.start()
        if (!::card.isInitialized) return
        when {
            waiting != null -> play(waiting.first, waiting.second)
            refusal == null -> play(card, resumeAtMs)
        }
    }

    override fun onStop() {
        foreground.stop()
        player?.let {
            resumeAtMs = it.currentPosition.coerceAtLeast(0)
            picture.player = null
            it.release()
        }
        player = null
        loadJob?.cancel()
        stopCountdown()
        main.removeCallbacks(hide)
        main.removeCallbacks(tick)
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        super.onStop()
    }

    override fun onDestroy() {
        scope.cancel()
        // A tap still waiting to be told single, a label still to hide: nothing runs on a screen that is gone
        main.removeCallbacksAndMessages(null)
        // Whatever built a player after onStop (it should not have) does not outlive the screen
        player?.let {
            picture.player = null
            it.release()
        }
        player = null
        super.onDestroy()
    }

    // ---- What plays

    /** Plays [args] from [startMs], or shows why it cannot be. While the activity is stopped it waits for onStart. */
    private fun play(args: TvCardArgs, startMs: Long) {
        if (!foreground.mayPlay(args to startMs)) {
            EventLog.d("tv", "${args.videoId} waits: the player is not in front")
            return
        }
        card = args
        kind = kindOf(args.kind)
        captionsDroppedFor = null
        retries = 0
        lastErrorAtMs = -RETRY_WINDOW_MS
        showCard()
        stopCountdown()
        TvPlayback.refusal(kind, null)?.let {
            refuse(it)
            return
        }
        pauseMusic()
        val p = player ?: buildPlayer().also { player = it }
        p.playWhenReady = true
        next?.cancel()
        val videoId = args.videoId
        next = scope.async(Dispatchers.IO) { relatedVideo(videoId) }
        load(startMs)
    }

    /**
     * Has the streams of the video ready (the resolve, and the probe of the picture the player starts with), then gives it
     * to the player at [startMs]. The captions come from that same resolve, as their addresses do not last.
     */
    private fun load(startMs: Long) {
        val p = player ?: return
        val videoId = card.videoId
        captionLoadFailed = false
        loading.visibility = View.VISIBLE
        loadJob?.cancel()
        loadJob = scope.launch {
            val found = try {
                withContext(Dispatchers.IO) {
                    val streams = SapocheApp.streams
                    streams.videoManifest(videoId, limit, SapocheApp.pictureBudgetKbps(), PictureDecoders::decodable, hdr = displayHdr)
                    val playable = VideoPicker.playable(streams.videos(videoId), hdr = displayHdr, decodable = PictureDecoders::decodable)
                    VideoPicker.heights(playable) to streams.captions(videoId)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                EventLog.w("tv", "$videoId cannot be played: ${e.javaClass.simpleName}: ${e.message}")
                if (TvPlayback.embeds(kind, e)) return@launch handToEmbed(startMs, "${e.javaClass.simpleName}: ${e.message}")
                refuse(TvPlayback.refusal(kind, e) ?: TvRefusal.CANNOT_PLAY_HERE, technical("${e.javaClass.simpleName}: ${e.message}", null))
                return@launch
            }
            heights = found.first
            captions = found.second
            caption = captionFor(captions)
            captionsButton.visibility = if (captions.isEmpty()) View.GONE else View.VISIBLE
            EventLog.d("tv", "$videoId heights=$heights captions=${captions.size} display=${displayHeight}p hdr=$displayHdr")
            p.setMediaItem(item(videoId, caption), startMs)
            p.prepare()
        }
    }

    private fun item(videoId: String, caption: CaptionTrack?): MediaItem = MediaItem.Builder()
        .setMediaId(videoId)
        .setUri(SapocheMediaSourceFactory.uri(videoId, withVideo = true))
        .setSubtitleConfigurations(
            listOfNotNull(
                caption?.let {
                    MediaItem.SubtitleConfiguration.Builder(Uri.parse(it.url))
                        .setMimeType(MimeTypes.TEXT_VTT)
                        .setLanguage(it.language)
                        .setLabel(it.name)
                        .setSelectionFlags(C.SELECTION_FLAG_DEFAULT)
                        .build()
                },
            ),
        )
        .build()

    private fun buildPlayer(): ExoPlayer {
        val http = SapocheApp.mediaData.httpFactory(ThroughputLogger())
        // The music's data sources, with the manifest made for this display: its height, and HDR where it shows it
        val dataSourceFactory = SapocheApp.mediaData.playerFactory(http) { videoId ->
            SapocheApp.streams.videoManifest(videoId, limit, SapocheApp.pictureBudgetKbps(), PictureDecoders::decodable, hdr = displayHdr)
                .toByteArray()
        }
        val pictures = PictureTrackSelector(this, { ceiling }, SapocheApp::pictureBudgetKbps, { displayHdr })
        // A video's picture is most of what is loaded: buffered by time as for any video, and in bytes capped at what a
        // TV with little memory holds (about 30 s of 4K, minutes of 1080p). The music's limits stay as they are
        val loadControl = DefaultLoadControl.Builder()
            .setBufferDurationsMs(30_000, 120_000, 2_500, 5_000)
            .setTargetBufferBytes(TARGET_BUFFER_BYTES)
            .build()
        val p = ExoPlayer.Builder(this, DefaultRenderersFactory(this).setEnableDecoderFallback(true))
            .setTrackSelector(pictures)
            .setMediaSourceFactory(SapocheMediaSourceFactory.forPlayer(dataSourceFactory))
            .setLoadControl(loadControl)
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(C.USAGE_MEDIA)
                    .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE)
                    .build(),
                /* handleAudioFocus = */ true,
            )
            .setHandleAudioBecomingNoisy(true)
            .build()
        p.addListener(Events())
        p.addAnalyticsListener(Measures())
        picture.player = p
        return p
    }

    /** The music stops for the video, through the same pause as the notification's; its queue stays as it is. */
    private fun pauseMusic() {
        val group = SapocheApp.group.value ?: return
        if (group.playerInfo().playing) {
            EventLog.d("tv", "the music is paused for a video")
            group.pauseFromOutside()
        }
    }

    private inner class Events : Player.Listener {
        override fun onPlaybackStateChanged(playbackState: Int) {
            loading.visibility = if (playbackState == Player.STATE_BUFFERING) View.VISIBLE else View.GONE
            if (playbackState == Player.STATE_ENDED) onEnded()
            showPlayPause()
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            if (isPlaying) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            showPlayPause()
        }

        override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) = showPlayPause()

        override fun onPlayerError(error: PlaybackException) {
            val p = player ?: return
            val videoId = card.videoId
            EventLog.e("tv", "$videoId error ${error.errorCodeName} cause=${error.cause?.javaClass?.simpleName}: ${error.cause?.message}")
            // The display shows HDR but the decoder could not take the HDR stream: once, the video goes on in SDR
            // The format that failed: the renderer's when a renderer failed (the audio one too), else the picture playing.
            // Only a picture is stepped down, loses HDR or is shown in the detail line; an audio error goes the normal way
            val renderer = (error as? ExoPlaybackException)?.takeIf { it.type == ExoPlaybackException.TYPE_RENDERER }
            val failing = if (renderer != null) renderer.rendererFormat else p.videoFormat
            val format = failing?.takeIf { TvPlayback.isPicture(it.sampleMimeType) }
            if (TvPlayback.dropHdr(error.errorCode, playingHdr = isHdr(format), hdrOn = displayHdr)) {
                EventLog.w("tv", "$videoId the decoder failed on HDR (${format?.codecs}): HDR is off for this player")
                displayHdr = false
                load(p.currentPosition)
                return
            }
            // The decoder could not take this picture: the video goes on from here, lower, and stays lower for the player
            val failedHeight = format?.let { VideoLevels.nominalHeight(it.width, it.height) }?.takeIf { it > 0 } ?: ceiling
            if (format != null) TvPlayback.stepDown(error.errorCode, failedHeight, heights)?.let { lower ->
                EventLog.w("tv", "$videoId the decoder failed at ${failedHeight}p (${format?.codecs}): ${lower}p from now on")
                limit = minOf(limit, lower)
                if ((chosenHeight ?: 0) > limit) chosenHeight = null
                ceiling = chosenHeight ?: limit
                load(p.currentPosition)
                return
            }
            // A try is given back once the video went on well for a while after the last error
            val position = p.currentPosition
            if (position > lastErrorAtMs + RETRY_WINDOW_MS) retries = 0
            lastErrorAtMs = position
            // Captions are not worth the video: they go when they were what failed, or before the video is given up on
            if (caption != null && (captionLoadFailed || (TvPlayback.worthRetrying(error) && retries >= MAX_RETRIES))) {
                dropCaptions(if (captionLoadFailed) "they could not be loaded" else "the video kept failing with them")
                return
            }
            if (TvPlayback.worthRetrying(error) && retries < MAX_RETRIES) {
                // Most often an address that expired or was turned away: resolve again and go on from here
                retries++
                EventLog.d("tv", "$videoId trying again with fresh addresses ($retries of $MAX_RETRIES)")
                SapocheApp.streams.invalidate(videoId)
                load(position)
            } else if (TvPlayback.embeds(kind, error)) {
                handToEmbed(position, "${error.errorCodeName}: ${error.cause?.message}")
            } else {
                val cause = error.cause
                refuse(
                    TvPlayback.refusal(kind, error) ?: TvRefusal.CANNOT_PLAY_HERE,
                    technical("${error.errorCodeName} · ${cause?.javaClass?.simpleName}: ${cause?.message}", format),
                )
            }
        }
    }

    /** Whether [format] is an HDR picture: VP9 Profile 2 as YouTube writes it, or an HDR transfer. */
    private fun isHdr(format: Format?): Boolean {
        if (format == null) return false
        val transfer = format.colorInfo?.colorTransfer
        return format.codecs?.let(VideoPicker::isHdr) == true ||
            transfer == C.COLOR_TRANSFER_ST2084 || transfer == C.COLOR_TRANSFER_HLG
    }

    /** What the log needs to tell how a long video loads, and the measure the picture's budget follows. */
    private inner class Measures : AnalyticsListener {
        override fun onBandwidthEstimate(eventTime: AnalyticsListener.EventTime, totalLoadTimeMs: Int, totalBytesLoaded: Long, bitrateEstimate: Long) {
            SapocheApp.noteBandwidth(bitrateEstimate / 1000)
        }

        override fun onVideoInputFormatChanged(eventTime: AnalyticsListener.EventTime, format: Format, decoderReuseEvaluation: DecoderReuseEvaluation?) {
            EventLog.d("tv", "${card.videoId} picture ${format.width}x${format.height} ${format.codecs} ${format.bitrate / 1000}kbps transfer=${format.colorInfo?.colorTransfer}")
        }

        override fun onLoadError(eventTime: AnalyticsListener.EventTime, loadEventInfo: LoadEventInfo, mediaLoadData: MediaLoadData, error: IOException, wasCanceled: Boolean) {
            // The streams are read through "sapoche" addresses; a plain web address is the captions' WebVTT
            val captions = loadEventInfo.dataSpec.uri.scheme.let { it == "http" || it == "https" }
            val what = if (captions) "captions" else "load"
            EventLog.w("tv", "${card.videoId} $what error at ${eventTime.currentPlaybackPositionMs / 1000}s: ${error.javaClass.simpleName}: ${error.message}")
            // wasCanceled is also true for an error the policy does not retry (an address turned away): no reason to wait
            if (captions) {
                // At once: the player waits for captions it cannot load (seen holding the picture for good on a 404), and
                // the retries are the streams', not theirs
                captionLoadFailed = true
                main.post { dropCaptions("they could not be loaded") }
            }
        }
    }

    /**
     * The video goes on in YouTube's embedded player ([TvEmbedActivity]), which hands its result to whoever opened this
     * player; this one ends. For a video whose streams YouTube would not give (made for kids), or that failed otherwise.
     */
    private fun handToEmbed(startMs: Long, why: String) {
        if (isFinishing) return
        EventLog.d("tv", "${card.videoId} handed to the embedded player from ${startMs / 1000}s ($why)")
        loadJob?.cancel()
        next?.cancel()
        player?.stop()
        startActivity(TvEmbedActivity.intent(this, card, startMs).addFlags(Intent.FLAG_ACTIVITY_FORWARD_RESULT))
        finish()
    }

    // ---- What is on screen

    private fun refuse(refusal: TvRefusal, detail: String? = null) {
        this.refusal = refusal
        loadJob?.cancel()
        stopCountdown()
        setLayer(TvLayer.PICTURE)
        loading.visibility = View.GONE
        player?.stop()
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val text = TvTexts.refusal(refusal)
        // What went wrong, in small type under the message: a TV without debugging has no other way to tell it
        message.text = if (detail == null) text else SpannableStringBuilder(text).apply {
            append("\n\n")
            val start = length
            append(detail)
            setSpan(RelativeSizeSpan(0.55f), start, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
        message.visibility = View.VISIBLE
        EventLog.d("tv", "${card.videoId} (${card.kind}) not played: $refusal" + (detail?.let { " ($it)" } ?: ""))
    }

    /** The technical side of a refusal: the error, the picture stream it was on, and this TV's screen and Android. */
    private fun technical(error: String, format: Format?): String = buildString {
        append(error.replace(Regex("https?://\\S+"), "<url>").take(240))
        format?.let { append("\n${it.sampleMimeType} ${it.codecs} ${it.width}x${it.height} ${it.frameRate}fps") }
        append("\nscreen ${displayHeight}p hdr=$displayHdr · Android ${Build.VERSION.RELEASE} · ${Build.MANUFACTURER} ${Build.MODEL}")
    }

    private fun showCard() {
        setResult(RESULT_OK, Intent().putExtra(RESULT_VIDEO_ID, card.videoId))
        titleView.text = card.title
        channelView.text = card.channel.orEmpty()
        channelView.visibility = if (card.channel.isNullOrBlank()) View.GONE else View.VISIBLE
        message.visibility = View.GONE
        refusal = null
    }

    private fun setLayer(new: TvLayer) {
        val old = layer
        layer = new
        when (new) {
            TvLayer.PICTURE -> {
                showOverlay(false)
                closeMenu()
            }
            TvLayer.CONTROLS -> {
                closeMenu()
                showOverlay(true)
                val focus = if (old == TvLayer.MENU) opener ?: playPause else playPause
                focus.requestFocus()
            }
            TvLayer.MENU -> {
                showOverlay(true)
                menuScroll.visibility = View.VISIBLE
                // The buttons under the menu are out of the focus's way while it is open
                buttons.descendantFocusability = ViewGroup.FOCUS_BLOCK_DESCENDANTS
                progress.isFocusable = false
            }
        }
        scheduleHide()
    }

    private fun closeMenu() {
        menuScroll.visibility = View.GONE
        buttons.descendantFocusability = ViewGroup.FOCUS_AFTER_DESCENDANTS
        progress.isFocusable = true
    }

    private fun showOverlay(shown: Boolean) {
        val visibility = if (shown) View.VISIBLE else View.GONE
        top.visibility = visibility
        bottom.visibility = visibility
        main.removeCallbacks(tick)
        if (shown) tick.run()
    }

    /** The controls go after a while without a key; any key starts the wait again. */
    private fun scheduleHide() {
        main.removeCallbacks(hide)
        if (layer != TvLayer.PICTURE || top.visibility == View.VISIBLE) main.postDelayed(hide, HIDE_AFTER_MS)
    }

    /** The progress timer again after a drag: at once, and every [PROGRESS_EVERY_MS] while the controls show. */
    private fun restartTick() {
        main.removeCallbacks(tick)
        if (top.visibility == View.VISIBLE) tick.run() else showProgress()
    }

    private fun showProgress() {
        val p = player ?: return
        val duration = p.duration.takeIf { it != C.TIME_UNSET && it > 0 } ?: 0L
        val position = p.currentPosition.coerceAtLeast(0)
        progress.progress = if (duration > 0) (position * 1000 / duration).toInt() else 0
        progress.secondaryProgress = if (duration > 0) (p.bufferedPosition * 1000 / duration).toInt() else 0
        time.text = if (duration > 0) "${clock(position)} / ${clock(duration)}" else clock(position)
    }

    private fun showPlayPause() {
        val p = player
        playPause.text = if (p != null && p.playWhenReady && p.playbackState != Player.STATE_ENDED) TvTexts.pause else TvTexts.play
    }

    // ---- Keys

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val key = keyOf(event.keyCode) ?: return super.dispatchKeyEvent(event)
        if (key == TvKey.BACK) {
            if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                // The callback took this press already: its release is let go too, as nothing passed its press on
                if (backPairs.isTwin(TvBackPairs.Way.KEY, event.eventTime)) return true
            } else {
                // Held, or let go: the same press, which a callback that comes after the release still belongs to
                backPairs.held(TvBackPairs.Way.KEY, event.eventTime)
            }
        }
        return when (event.action) {
            KeyEvent.ACTION_DOWN -> {
                if (handle(key, event.repeatCount)) {
                    passedDown.remove(event.keyCode)
                    true
                } else {
                    passedDown.add(event.keyCode)
                    super.dispatchKeyEvent(event)
                }
            }
            // A release whose press was not passed on (or happened before this screen) is nobody's
            KeyEvent.ACTION_UP -> if (passedDown.remove(event.keyCode)) super.dispatchKeyEvent(event) else true
            else -> super.dispatchKeyEvent(event)
        }
    }

    /** Does what [key] means now; false when it is the focused view's to take (moving the focus, a click). */
    private fun handle(key: TvKey, repeatCount: Int): Boolean {
        scheduleHide()
        val action = TvRemote.action(key, layer, repeatCount)
        // A held Back: one step per press, never out of the player by holding it
        if (action == TvAction.Ignore) return true
        refusal?.let {
            if (key == TvKey.BACK) leave("Back on the message $it")
            return true
        }
        if (upNext != null) {
            when (key) {
                TvKey.OK -> playUpNext()
                // Stays on the last picture
                TvKey.BACK -> stopCountdown()
                else -> Unit
            }
            return true
        }
        // On the progress bar, left and right move in the video as they do over the picture
        if (layer == TvLayer.CONTROLS && progress.isFocused && (key == TvKey.LEFT || key == TvKey.RIGHT)) {
            val step = TvRemote.seekStep(repeatCount)
            seekBy(if (key == TvKey.LEFT) -step else step)
            return true
        }
        // Along the buttons, left and right go to the next one that shows (the framework's search leaps to the progress bar)
        if (layer == TvLayer.CONTROLS && (key == TvKey.LEFT || key == TvKey.RIGHT)) {
            val shown = (0 until buttons.childCount).map { buttons.getChildAt(it) }.filter { it.visibility == View.VISIBLE }
            val at = shown.indexOfFirst { it.isFocused }
            if (at >= 0) {
                shown.getOrNull(if (key == TvKey.LEFT) at - 1 else at + 1)?.requestFocus()
                return true
            }
        }
        return when (action) {
            TvAction.TogglePlay -> {
                togglePlay()
                true
            }
            TvAction.Play -> {
                player?.let { if (it.playbackState == Player.STATE_ENDED) it.seekTo(0) }
                player?.play()
                true
            }
            TvAction.Pause -> {
                player?.pause()
                true
            }
            is TvAction.SeekBy -> {
                seekBy(action.ms)
                true
            }
            is TvAction.Show -> {
                setLayer(action.layer)
                true
            }
            TvAction.Leave -> {
                leave("Back over the picture")
                true
            }
            TvAction.PlayNext -> {
                playNextNow()
                true
            }
            // Over the picture alone there is nothing to pass it to
            TvAction.PassToControls -> layer == TvLayer.PICTURE
            TvAction.Ignore -> true
        }
    }

    private fun leave(reason: String) {
        EventLog.d("tv", "${card.videoId} player closed: $reason")
        finish()
    }

    private fun togglePlay() {
        val p = player ?: return
        when {
            p.playbackState == Player.STATE_ENDED -> {
                p.seekTo(0)
                p.play()
            }
            p.playWhenReady -> p.pause()
            else -> p.play()
        }
        // Over the picture the controls show for a moment, so that the change is seen
        if (layer == TvLayer.PICTURE) peek()
    }

    private fun seekBy(ms: Long) {
        val p = player ?: return
        if (p.mediaItemCount == 0) return
        val duration = p.duration
        var target = (p.currentPosition + ms).coerceAtLeast(0)
        if (duration != C.TIME_UNSET) target = target.coerceAtMost(duration)
        p.seekTo(target)
        // Over the picture the progress shows, and the keys go on seeking: the focus is not given to the buttons
        if (layer == TvLayer.PICTURE) peek()
        showProgress()
    }

    /** The controls on screen while the keys stay the picture's. */
    private fun peek() {
        showOverlay(true)
        scheduleHide()
    }

    // ---- Touch

    private val taps = TvTaps()
    private var downX = 0f
    private var downY = 0f
    private val hideSeekLabels = Runnable {
        seekLeft.visibility = View.GONE
        seekRight.visibility = View.GONE
    }

    /** Taps on the picture, read by [TvTaps]: one shows or hides the controls, two on a side seek, two in the middle pause. */
    @SuppressLint("ClickableViewAccessibility")
    private fun onPictureTouch(view: View, event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                downX = event.x
                downY = event.y
            }
            MotionEvent.ACTION_UP -> {
                val slop = ViewConfiguration.get(this).scaledTouchSlop
                // A finger that moved was not a tap; a refused video has nothing to show but the message
                if (abs(event.x - downX) > slop || abs(event.y - downY) > slop || refusal != null) return true
                onTap(TvTouch.side(event.x, view.width.toFloat()))
            }
        }
        return true
    }

    private fun onTap(side: TvSide) {
        when (val tap = taps.up(side, SystemClock.uptimeMillis())) {
            TvTap.Wait -> main.postDelayed({ if (taps.singleTap(SystemClock.uptimeMillis())) onSingleTap() }, TvTaps.DOUBLE_TAP_MS)
            is TvTap.Do -> when (val action = tap.action) {
                is TvAction.SeekBy -> {
                    seekBy(action.ms)
                    showSeekLabel(side, if (action.ms < 0) -tap.streakMs else tap.streakMs)
                }
                TvAction.TogglePlay -> togglePlay()
                else -> Unit
            }
        }
    }

    /** One tap alone: the controls come or go, and an open menu closes. */
    private fun onSingleTap() {
        setLayer(if (layer == TvLayer.CONTROLS) TvLayer.PICTURE else TvLayer.CONTROLS)
    }

    private fun showSeekLabel(side: TvSide, totalMs: Long) {
        val label = if (side == TvSide.LEFT) seekLeft else seekRight
        (if (label === seekLeft) seekRight else seekLeft).visibility = View.GONE
        label.text = TvTexts.seekBy(totalMs)
        label.visibility = View.VISIBLE
        main.removeCallbacks(hideSeekLabels)
        main.postDelayed(hideSeekLabels, SEEK_LABEL_MS)
    }

    /** A finger on the progress bar: the bar follows it, and the video goes to that point when it lifts. */
    @SuppressLint("ClickableViewAccessibility")
    private fun onProgressTouch(view: View, event: MotionEvent): Boolean {
        val p = player ?: return false
        val duration = p.duration.takeIf { it != C.TIME_UNSET && it > 0 } ?: return false
        val target = TvTouch.position(event.x, view.width.toFloat(), duration)
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_MOVE -> {
                main.removeCallbacks(hide)
                // The progress timer would put the bar back where the video is while the finger moves it
                main.removeCallbacks(tick)
                progress.progress = (target * 1000 / duration).toInt()
                time.text = "${clock(target)} / ${clock(duration)}"
            }
            MotionEvent.ACTION_UP -> {
                p.seekTo(target)
                restartTick()
                scheduleHide()
            }
            MotionEvent.ACTION_CANCEL -> {
                restartTick()
                scheduleHide()
            }
        }
        return true
    }

    // ---- Buttons and their menus

    private fun onButton(button: View) {
        val p = player ?: return
        when (button) {
            playPause -> togglePlay()
            nextButton -> playNextNow()
            startOver -> {
                p.seekTo(0)
                p.play()
            }
            captionsButton -> openMenu(
                button,
                listOf(TvTexts.off) + captions.map { it.name.ifBlank { it.language } },
                selected = caption?.let { captions.indexOf(it) + 1 } ?: 0,
            ) { index -> chooseCaption(captions.getOrNull(index - 1)) }
            qualityButton -> {
                val offered = heights.filter { it <= limit }.ifEmpty { heights }.sortedDescending()
                val playing = p.videoSize.height.takeIf { it > 0 }
                openMenu(
                    button,
                    listOf(TvTexts.auto(if (chosenHeight == null) playing else null)) + offered.map { "${it}p" },
                    selected = chosenHeight?.let { offered.indexOf(it) + 1 } ?: 0,
                ) { index ->
                    chosenHeight = offered.getOrNull(index - 1)
                    // The selector reads it at the next piece of the picture it fetches
                    ceiling = chosenHeight ?: limit
                    EventLog.d("tv", "${card.videoId} quality ${chosenHeight?.let { "${it}p" } ?: "auto"}")
                }
            }
            speedButton -> {
                val now = p.playbackParameters.speed
                openMenu(
                    button,
                    SPEEDS.map { if (it == 1f) TvTexts.normalSpeed else "${speedText(it)}×" },
                    selected = SPEEDS.indexOfFirst { it == now }.coerceAtLeast(0),
                ) { index -> p.setPlaybackSpeed(SPEEDS[index]) }
            }
        }
    }

    private fun openMenu(from: View, options: List<String>, selected: Int, choose: (Int) -> Unit) {
        opener = from
        menu.removeAllViews()
        val accent = accent()
        options.forEachIndexed { index, label ->
            val row = TextView(this).apply {
                text = (if (index == selected) "✓  " else "    ") + label
                textSize = 18f
                setTextColor(0xFFFFFFFF.toInt())
                setPadding(dp(24), dp(12), dp(24), dp(12))
                isFocusable = true
                isClickable = true
                background = buttonBackground(accent, idle = 0)
                setOnClickListener {
                    choose(index)
                    setLayer(TvLayer.CONTROLS)
                }
            }
            menu.addView(row, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        }
        setLayer(TvLayer.MENU)
        (menu.getChildAt(selected) ?: menu.getChildAt(0))?.requestFocus()
    }

    /**
     * Plays the video on from where it is without its captions, which the player could not have, rather than lose it. The
     * person's choice stays remembered: the next video's may load.
     */
    private fun dropCaptions(why: String) {
        val shown = caption ?: return
        val videoId = card.videoId
        if (captionsDroppedFor == videoId) return
        EventLog.w("tv", "$videoId captions ${shown.language} dropped for this video: $why")
        captionsDroppedFor = videoId
        player?.let { load(it.currentPosition) }
    }

    private fun chooseCaption(track: CaptionTrack?) {
        val prefs = getSharedPreferences("sapoche", MODE_PRIVATE).edit()
        if (track == null) prefs.remove(CAPTIONS_PREF) else prefs.putString(CAPTIONS_PREF, track.language)
        prefs.apply()
        wantedCaption = track?.let { it.language to it.auto }
        captionsDroppedFor = null
        EventLog.d("tv", "${card.videoId} captions ${track?.language ?: "off"}")
        // The captions are part of what the player was given: it is given the video again, from where it is
        player?.let { load(it.currentPosition) }
    }

    /** The captions chosen in this player (language, made by speech recognition), or null to take the remembered language. */
    private var wantedCaption: Pair<String, Boolean>? = null

    /** The track of [tracks] to show: the one chosen here, else one of the language chosen last time, written ones first. */
    private fun captionFor(tracks: List<CaptionTrack>): CaptionTrack? {
        if (captionsDroppedFor == card.videoId) return null
        wantedCaption?.let { (language, auto) ->
            return tracks.firstOrNull { it.language == language && it.auto == auto } ?: tracks.firstOrNull { it.language == language }
        }
        val language = getSharedPreferences("sapoche", MODE_PRIVATE).getString(CAPTIONS_PREF, null) ?: return null
        return tracks.filter { it.language == language }.minByOrNull { if (it.auto) 1 else 0 }
    }

    // ---- Up next

    private fun onEnded() {
        if (upNext != null || refusal != null) return
        setLayer(TvLayer.PICTURE)
        val pending = next ?: return
        scope.launch {
            val following = pending.await() ?: return@launch
            if (player?.playbackState != Player.STATE_ENDED || upNext != null) return@launch
            upNext = following
            countdown = UP_NEXT_SECONDS
            upNextLabel.text = TvTexts.upNextIn(countdown)
            upNextTitle.text = following.title
            upNextCard.visibility = View.VISIBLE
            SapocheApp.streams.warm(listOf(following.id))
            main.postDelayed(countdownTick, 1_000)
        }
    }

    private fun playUpNext() {
        val following = upNext ?: return
        stopCountdown()
        play(TvCardArgs(following.id, following.kind.name, following.title, following.channel), 0)
    }

    private fun playNextNow() {
        if (upNext != null) return playUpNext()
        val pending = next ?: return
        scope.launch {
            val following = pending.await() ?: return@launch
            play(TvCardArgs(following.id, following.kind.name, following.title, following.channel), 0)
        }
    }

    private fun stopCountdown() {
        main.removeCallbacks(countdownTick)
        upNext = null
        if (::upNextCard.isInitialized) upNextCard.visibility = View.GONE
    }

    /** The first video YouTube puts beside [videoId]; null when there is none or it could not be asked. */
    private suspend fun relatedVideo(videoId: String): TvCard? = try {
        SapocheApp.tv.watch(videoId).related.asSequence().flatMap { it.cards }.firstOrNull { it.kind == TvKind.VIDEO && it.id != videoId }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        EventLog.w("tv", "$videoId: what plays next could not be had: ${e.javaClass.simpleName}: ${e.message}")
        null
    }

    // ---- Setting up

    private fun bindViews() {
        picture = findViewById(R.id.tv_picture)
        loading = findViewById(R.id.tv_loading)
        message = findViewById(R.id.tv_message)
        top = findViewById(R.id.tv_top)
        bottom = findViewById(R.id.tv_bottom)
        titleView = findViewById(R.id.tv_title)
        channelView = findViewById(R.id.tv_channel)
        progress = findViewById(R.id.tv_progress)
        time = findViewById(R.id.tv_time)
        buttons = findViewById(R.id.tv_buttons)
        playPause = findViewById(R.id.tv_play_pause)
        nextButton = findViewById(R.id.tv_next)
        seekLeft = findViewById(R.id.tv_seek_left)
        seekRight = findViewById(R.id.tv_seek_right)
        captionsButton = findViewById(R.id.tv_captions)
        qualityButton = findViewById(R.id.tv_quality)
        speedButton = findViewById(R.id.tv_speed)
        startOver = findViewById(R.id.tv_start_over)
        menuScroll = findViewById(R.id.tv_menu_scroll)
        menu = findViewById(R.id.tv_menu)
        upNextCard = findViewById(R.id.tv_up_next)
        upNextLabel = findViewById(R.id.tv_up_next_label)
        upNextTitle = findViewById(R.id.tv_up_next_title)
    }

    private fun styleViews() {
        val accent = accent()
        playPause.text = TvTexts.pause
        captionsButton.text = TvTexts.captions
        captionsButton.visibility = View.GONE
        qualityButton.text = TvTexts.quality
        speedButton.text = TvTexts.speed
        startOver.text = TvTexts.startOver
        nextButton.text = TvTexts.next
        for (button in listOf(playPause, nextButton, captionsButton, qualityButton, speedButton, startOver)) {
            button.background = buttonBackground(accent, idle = IDLE_BUTTON)
            button.setOnClickListener(::onButton)
        }
        // Touch, for a TV with a touch screen or a mouse, and the emulator: taps on the picture, a finger on the progress
        picture.setOnTouchListener(::onPictureTouch)
        progress.setOnTouchListener(::onProgressTouch)
        progress.progressTintList = android.content.res.ColorStateList.valueOf(accent)
        progress.secondaryProgressTintList = android.content.res.ColorStateList.valueOf(0x66FFFFFF)
        progress.background = StateListDrawable().apply {
            addState(intArrayOf(android.R.attr.state_focused), GradientDrawable().apply {
                cornerRadius = dp(6).toFloat()
                setStroke(dp(2), accent)
            })
        }
        top.background = GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM, intArrayOf(SCRIM, 0))
        bottom.background = GradientDrawable(GradientDrawable.Orientation.BOTTOM_TOP, intArrayOf(SCRIM, 0))
        upNextCard.background = GradientDrawable().apply {
            cornerRadius = dp(12).toFloat()
            setColor(0xE61F1B1D.toInt())
            setStroke(dp(2), accent)
        }
        findViewById<TextView>(R.id.tv_up_next_hint).text = TvTexts.upNextHint
    }

    /** The display the picture goes to: how tall it is in its current mode, and whether it shows HDR. */
    private fun readDisplay() {
        val shown: Display? = if (Build.VERSION.SDK_INT >= 30) display else @Suppress("DEPRECATION") windowManager.defaultDisplay
        if (shown == null) return
        if (Build.VERSION.SDK_INT >= 23) {
            val mode = shown.mode
            displayHeight = minOf(mode.physicalWidth, mode.physicalHeight).takeIf { it > 0 } ?: displayHeight
        }
        if (Build.VERSION.SDK_INT >= 24) {
            @Suppress("DEPRECATION")
            displayHdr = shown.hdrCapabilities?.supportedHdrTypes?.isNotEmpty() == true
        }
        EventLog.d("tv", "display ${displayHeight}p hdr=$displayHdr")
    }

    /** The accent colour chosen in the app (kept by its Flutter side), else Sapoche's own. */
    private fun accent(): Int = try {
        getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE).getLong("flutter.accent", DEFAULT_ACCENT).toInt()
    } catch (e: ClassCastException) {
        DEFAULT_ACCENT.toInt()
    }

    private fun buttonBackground(accent: Int, idle: Int): Drawable = StateListDrawable().apply {
        addState(intArrayOf(android.R.attr.state_focused), rounded(accent))
        addState(intArrayOf(), rounded(idle))
    }

    private fun rounded(color: Int) = GradientDrawable().apply {
        cornerRadius = dp(8).toFloat()
        setColor(color)
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()

    companion object {
        const val REQUEST_CODE = 0x7E1
        const val RESULT_VIDEO_ID = "videoId"
        private const val EXTRA_VIDEO_ID = "videoId"
        private const val EXTRA_KIND = "kind"
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_CHANNEL = "channel"

        private const val HIDE_AFTER_MS = 4_000L
        /** How long the "+20 s" of taps on a side stays. */
        private const val SEEK_LABEL_MS = 800L
        private const val PROGRESS_EVERY_MS = 500L
        private const val UP_NEXT_SECONDS = 10
        private const val MAX_RETRIES = 2
        private const val RETRY_WINDOW_MS = 60_000L

        private const val TARGET_BUFFER_BYTES = 96 * 1024 * 1024
        private const val CAPTIONS_PREF = "tv_captions"
        private const val DEFAULT_ACCENT = 0xFFC4456BL
        private const val IDLE_BUTTON = 0x33FFFFFF
        private const val SCRIM = 0xCC000000.toInt()
        private val SPEEDS = listOf(0.5f, 0.75f, 1f, 1.25f, 1.5f, 2f)

        fun intent(context: Context, card: TvCardArgs): Intent = Intent(context, TvPlayerActivity::class.java)
            .putExtra(EXTRA_VIDEO_ID, card.videoId)
            .putExtra(EXTRA_KIND, card.kind)
            .putExtra(EXTRA_TITLE, card.title)
            .putExtra(EXTRA_CHANNEL, card.channel)

        /** Opens the player on [card]; from an activity, for a result that carries [RESULT_VIDEO_ID]. */
        fun start(context: Context, card: TvCardArgs) {
            val intent = intent(context, card)
            if (context is Activity) context.startActivityForResult(intent, REQUEST_CODE)
            else context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }

        private fun argsOf(intent: Intent?): TvCardArgs? {
            val videoId = intent?.getStringExtra(EXTRA_VIDEO_ID)?.takeIf { it.isNotBlank() } ?: return null
            return TvCardArgs(
                videoId,
                intent.getStringExtra(EXTRA_KIND) ?: TvKind.VIDEO.name,
                intent.getStringExtra(EXTRA_TITLE).orEmpty(),
                intent.getStringExtra(EXTRA_CHANNEL),
            )
        }

        private fun kindOf(name: String): TvKind = runCatching { TvKind.valueOf(name.uppercase()) }.getOrDefault(TvKind.VIDEO)

        /** The remote's key for [keyCode]; null for any other key. */
        internal fun keyOf(keyCode: Int): TvKey? = when (keyCode) {
            KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER -> TvKey.OK
            KeyEvent.KEYCODE_DPAD_LEFT -> TvKey.LEFT
            KeyEvent.KEYCODE_DPAD_RIGHT -> TvKey.RIGHT
            KeyEvent.KEYCODE_DPAD_UP -> TvKey.UP
            KeyEvent.KEYCODE_DPAD_DOWN -> TvKey.DOWN
            KeyEvent.KEYCODE_BACK, KeyEvent.KEYCODE_ESCAPE -> TvKey.BACK
            KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, KeyEvent.KEYCODE_HEADSETHOOK -> TvKey.PLAY_PAUSE
            KeyEvent.KEYCODE_MEDIA_PLAY -> TvKey.PLAY
            KeyEvent.KEYCODE_MEDIA_PAUSE -> TvKey.PAUSE
            KeyEvent.KEYCODE_MEDIA_FAST_FORWARD -> TvKey.FAST_FORWARD
            KeyEvent.KEYCODE_MEDIA_REWIND -> TvKey.REWIND
            KeyEvent.KEYCODE_MEDIA_NEXT -> TvKey.NEXT
            else -> null
        }

        private fun clock(ms: Long): String {
            val seconds = ms / 1000
            val h = seconds / 3600
            val m = seconds % 3600 / 60
            val s = seconds % 60
            return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%d:%02d".format(m, s)
        }

        private fun speedText(speed: Float): String = if (speed == speed.toInt().toFloat()) speed.toInt().toString() else speed.toString()
    }
}
