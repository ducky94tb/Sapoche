package app.sapoche.tube

import android.app.Activity
import android.content.Context
import android.media.AudioManager
import android.provider.Settings
import android.view.WindowManager
import app.sapoche.EventLog
import app.sapoche.tv.TvCardArgs
import app.sapoche.tv.TvEmbedActivity
import io.flutter.embedding.engine.renderer.FlutterRenderer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import kotlin.math.roundToInt

/**
 * The channels of the phone's YouTube mode: `app.sapoche/tube` drives its [TubePlayer] and the screen around it (the
 * window's brightness, the media volume, YouTube's embedded player for a video the player cannot have), and
 * `app.sapoche/tube/events` streams the player's state. The picture is a texture made once and kept; `open` answers its id.
 */
class TubeBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
    private val renderer: FlutterRenderer,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private var sink: EventChannel.EventSink? = null
    private var last: Map<String, Any?> = emptyMap()
    private val player: TubePlayer = TubePlayer(activity) { state ->
        follow(state)
        pip.offer(
            video = state["videoId"] != null && state["error"] == null && state["embed"] != true,
            playing = state["playing"] == true,
            width = state["width"] as? Int ?: 0,
            height = state["height"] as? Int ?: 0,
        )
        send(state)
    }
    private val pip = TubePip(activity) { player.toggle() }

    /** Sends [state] to the screens with whether the app is in the small window, which they show only the picture in. */
    private fun send(state: Map<String, Any?>) {
        last = state
        sink?.success(state + ("pip" to pip.active))
    }
    private var picture: TextureRegistry.SurfaceProducer? = null

    init {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
        EventChannel(messenger, EVENTS).setStreamHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            result.success(handle(call))
        } catch (e: Exception) {
            EventLog.d("tube", "${call.method} failed: ${e.javaClass.simpleName}: ${e.message}")
            result.error("tube", e.message ?: e.javaClass.simpleName, null)
        }
    }

    private fun handle(call: MethodCall): Any? = when (call.method) {
        "open" -> {
            val texture = texture()
            val metrics = activity.resources.displayMetrics
            player.open(
                call.argument<String>("videoId").orEmpty(),
                call.argument<String>("kind") ?: "VIDEO",
                (call.argument<Number>("startMs") ?: 0).toLong(),
                screenShortSide = minOf(metrics.widthPixels, metrics.heightPixels),
                storedCeiling = activity.getSharedPreferences("sapoche", Context.MODE_PRIVATE).getInt(CEILING_PREF, 0),
            )
            texture
        }
        "play" -> player.play()
        "pause" -> player.pause()
        "seekTo" -> player.seekTo((call.argument<Number>("ms") ?: 0).toLong())
        "stop" -> player.stop()
        "volume" -> volume()
        "setVolume" -> setVolume((call.argument<Number>("value") ?: 0).toDouble())
        "brightness" -> brightness()
        "setBrightness" -> setBrightness((call.argument<Number>("value") ?: 0).toDouble())
        "resetBrightness" -> setWindowBrightness(WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE)
        "keepScreenOn" -> {
            if (call.argument<Boolean>("on") == true) activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            else activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            null
        }
        "openEmbedded" -> {
            val card = TvCardArgs(call.argument<String>("videoId").orEmpty(), "VIDEO", call.argument<String>("title").orEmpty(), null)
            player.stop()
            activity.startActivity(TvEmbedActivity.intent(activity, card, (call.argument<Number>("startMs") ?: 0).toLong()))
            null
        }
        "videoCeiling" -> activity.getSharedPreferences("sapoche", Context.MODE_PRIVATE).getInt(CEILING_PREF, 0)
        "setVideoCeiling" -> {
            val height = (call.argument<Number>("height") ?: 0).toInt().coerceAtLeast(0)
            activity.getSharedPreferences("sapoche", Context.MODE_PRIVATE).edit().putInt(CEILING_PREF, height).apply()
            null
        }
        else -> throw IllegalArgumentException("Unknown tube method ${call.method}")
    }

    /** The texture the player draws into, made on first use and resized to each picture by the player's size. */
    private fun texture(): Long {
        picture?.let { return it.id() }
        val producer = renderer.createSurfaceProducer()
        producer.setSize(DEFAULT_WIDTH, DEFAULT_HEIGHT)
        producer.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
            override fun onSurfaceAvailable() = player.setSurface(producer.surface)
            override fun onSurfaceCleanup() = player.setSurface(null)
        })
        player.setSurface(producer.surface)
        picture = producer
        return producer.id()
    }

    /** The picture's size changed: the texture follows, so that it is not scaled twice. */
    private fun follow(state: Map<String, Any?>) {
        val producer = picture ?: return
        val w = state["width"] as? Int ?: 0
        val h = state["height"] as? Int ?: 0
        if (w > 0 && h > 0 && (w != producer.width || h != producer.height)) {
            producer.setSize(w, h)
            player.setSurface(producer.surface)
        }
    }

    private val audio get() = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    /** The media volume, 0 to 1. */
    private fun volume(): Double {
        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
        return audio.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble() / max
    }

    /** Sets the media volume to [value] (0 to 1) without the system's slider; answers the volume it landed on. */
    private fun setVolume(value: Double): Double {
        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
        audio.setStreamVolume(AudioManager.STREAM_MUSIC, (value.coerceIn(0.0, 1.0) * max).roundToInt(), 0)
        return volume()
    }

    /** The window's brightness, 0 to 1: its own when set, else the system's. */
    private fun brightness(): Double {
        val own = activity.window.attributes.screenBrightness
        if (own >= 0) return own.toDouble()
        return try {
            Settings.System.getInt(activity.contentResolver, Settings.System.SCREEN_BRIGHTNESS) / 255.0
        } catch (e: Settings.SettingNotFoundException) {
            0.5
        }
    }

    private fun setBrightness(value: Double): Double {
        setWindowBrightness(value.coerceIn(MIN_BRIGHTNESS, 1.0).toFloat())
        return brightness()
    }

    private fun setWindowBrightness(value: Float): Any? {
        val attributes = activity.window.attributes
        attributes.screenBrightness = value
        activity.window.attributes = attributes
        return null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        if (last.isNotEmpty()) events.success(last + ("pip" to pip.active))
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    /**
     * The app is no longer seen (the screen went off, the small window was closed, another app on top of the window): a
     * video does not go on unseen. In the small window the app is paused but still seen, and the video plays on.
     */
    fun onStop() {
        stopped = true
        if (!pip.active) player.pause()
    }

    fun onStart() {
        stopped = false
    }

    /** The app is not on the screen (stopped), the small window aside. */
    private var stopped = false

    fun onUserLeaveHint() = pip.onUserLeaveHint()

    /**
     * The app went into the small window or came back: the screens show only the picture there. Closing the window stops
     * the app first and tells it it left the window after: the video is paused then, as it is no longer seen.
     */
    fun onPictureInPictureChanged() {
        if (!pip.active && stopped) player.pause()
        send(last)
    }

    fun dispose() {
        pip.dispose()
        player.dispose()
        picture?.release()
        picture = null
        sink = null
    }

    companion object {
        const val CHANNEL = "app.sapoche/tube"
        const val EVENTS = "app.sapoche/tube/events"
        /** The YouTube mode's ceiling for the picture in the "sapoche" preferences; 0 is Auto, the screen's. */
        const val CEILING_PREF = "tube_video_height"
        private const val DEFAULT_WIDTH = 1280
        private const val DEFAULT_HEIGHT = 720
        /** Never quite black: a swipe all the way down still leaves the picture to be seen. */
        private const val MIN_BRIGHTNESS = 0.02
    }
}
