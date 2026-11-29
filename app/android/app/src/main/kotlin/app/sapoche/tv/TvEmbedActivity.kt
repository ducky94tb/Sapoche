package app.sapoche.tv

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.RelativeSizeSpan
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.WindowManager
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.window.OnBackInvokedDispatcher
import app.sapoche.EventLog
import app.sapoche.core.tv.TvAction
import app.sapoche.core.tv.TvBackPairs
import app.sapoche.core.tv.TvEmbed
import app.sapoche.core.tv.TvEmbedEvent
import app.sapoche.core.tv.TvKey
import app.sapoche.core.tv.TvLayer
import app.sapoche.core.tv.TvRefusal
import app.sapoche.core.tv.TvRemote

/**
 * A video the app gets no streams for (YouTube refuses them for made-for-kids videos), played in YouTube's embedded player
 * in a WebView ([TvEmbed]). The TV's player hands it here; normal videos never come. YouTube's player is shown as it is,
 * logo, controls and ads included. The remote drives it: OK and play/pause pause or play, left and right (and the
 * fast-forward keys) move in the video as in the TV's player, Back leaves. A small label with the time shows for a
 * moment after a key, under the picture's middle, clear of YouTube's own title, time and buttons. When the video ends, or the player cannot play it, the screen ends or says so; it finishes with the
 * video's id as [TvPlayerActivity.RESULT_VIDEO_ID], for the screen behind it to put the focus on.
 */
class TvEmbedActivity : Activity() {

    private val main = Handler(Looper.getMainLooper())
    private val backPairs = TvBackPairs()

    private lateinit var videoId: String
    private var web: WebView? = null
    private lateinit var overlay: LinearLayout
    private lateinit var timeView: TextView
    private lateinit var message: TextView

    private var ready = false
    private var failed = false
    private var playing = false
    private var positionMs = 0L
    private var durationMs = 0L

    private val hideOverlay = Runnable { overlay.visibility = View.GONE }
    private val notLoaded = Runnable {
        if (!ready) fail("YouTube's embedded player did not load in ${LOAD_TIMEOUT_MS / 1000} s")
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        videoId = intent.getStringExtra(EXTRA_VIDEO_ID).orEmpty()
        val startMs = intent.getLongExtra(EXTRA_START_MS, 0)
        setResult(RESULT_OK, Intent().putExtra(TvPlayerActivity.RESULT_VIDEO_ID, videoId))

        val root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        message = TextView(this).apply {
            setTextColor(Color.WHITE)
            textSize = 28f
            gravity = Gravity.CENTER
            visibility = View.GONE
        }
        overlay = buildOverlay()
        setContentView(root)

        val page = try {
            TvEmbed.page(videoId, startMs / 1000)
        } catch (e: IllegalArgumentException) {
            null
        }
        val view = try {
            page?.let { WebView(this) }
        } catch (e: Exception) {
            // No WebView on this TV, or one that is turned off or broken
            EventLog.w("tv", "$videoId the embedded player has no WebView: ${e.javaClass.simpleName}: ${e.message}")
            null
        }
        if (view != null) {
            web = view
            view.setBackgroundColor(Color.BLACK)
            view.settings.javaScriptEnabled = true
            view.settings.mediaPlaybackRequiresUserGesture = false
            // The keys are the remote's, through this screen: the page never takes the focus away from it
            view.isFocusable = false
            view.isFocusableInTouchMode = false
            view.webChromeClient = WebChromeClient()
            view.addJavascriptInterface(Bridge(), TvEmbed.BRIDGE)
            root.addView(view, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
            view.loadDataWithBaseURL("${TvEmbed.ORIGIN}/", page!!, "text/html", "utf-8", null)
            main.postDelayed(notLoaded, LOAD_TIMEOUT_MS)
            EventLog.d("tv", "$videoId plays in the embedded player from ${startMs / 1000}s")
        }
        root.addView(overlay, FrameLayout.LayoutParams(FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL).apply {
            bottomMargin = dp(OVERLAY_BOTTOM_DP)
        })
        root.addView(message, FrameLayout.LayoutParams(FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.CENTER).apply {
            marginStart = dp(96)
            marginEnd = dp(96)
        })
        if (page == null) fail("not a YouTube video id: $videoId")
        else if (view == null) fail("this TV has no working WebView")
        else showOverlay()

        if (Build.VERSION.SDK_INT >= 33) {
            onBackInvokedDispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT) {
                if (!backPairs.isTwin(TvBackPairs.Way.CALLBACK, SystemClock.uptimeMillis())) leave("Back")
            }
        }
    }

    override fun onResume() {
        super.onResume()
        web?.onResume()
    }

    override fun onPause() {
        // Nothing plays behind another screen, or with the TV's home in front
        script("pause()")
        web?.onPause()
        super.onPause()
    }

    override fun onDestroy() {
        main.removeCallbacksAndMessages(null)
        web?.let {
            (it.parent as? FrameLayout)?.removeView(it)
            it.destroy()
        }
        web = null
        super.onDestroy()
    }

    /** What the page says, on the page's own thread: acted on, on the screen's. */
    private inner class Bridge {
        @JavascriptInterface
        fun send(text: String) {
            val event = TvEmbed.event(text) ?: return
            main.post { onEvent(event) }
        }
    }

    private fun onEvent(event: TvEmbedEvent) {
        if (isFinishing || isDestroyed) return
        when (event) {
            TvEmbedEvent.Ready -> {
                EventLog.d("tv", "$videoId embedded player ready")
                ready = true
                main.removeCallbacks(notLoaded)
            }
            is TvEmbedEvent.Playing -> {
                if (event.playing != playing) EventLog.d("tv", "$videoId embedded player ${if (event.playing) "plays" else "paused"} at ${positionMs / 1000}s")
                playing = event.playing
                if (playing) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                showTime()
            }
            is TvEmbedEvent.Progress -> {
                positionMs = event.positionMs
                durationMs = event.durationMs
                showTime()
            }
            TvEmbedEvent.Ended -> leave("the video ended")
            is TvEmbedEvent.Failed -> fail(TvEmbed.detail(event.code))
        }
    }

    // ---- Keys

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val key = TvPlayerActivity.keyOf(event.keyCode) ?: return super.dispatchKeyEvent(event)
        if (key == TvKey.BACK) {
            if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                if (backPairs.isTwin(TvBackPairs.Way.KEY, event.eventTime)) return true
            } else {
                backPairs.held(TvBackPairs.Way.KEY, event.eventTime)
            }
        }
        if (event.action != KeyEvent.ACTION_DOWN) return true
        if (failed) {
            if (key == TvKey.BACK) leave("Back on the message")
            return true
        }
        when (val action = TvRemote.action(key, TvLayer.PICTURE, event.repeatCount)) {
            TvAction.TogglePlay -> script("toggle()")
            TvAction.Play -> script("play()")
            TvAction.Pause -> script("pause()")
            is TvAction.SeekBy -> {
                script("seekBy(${action.ms / 1000.0})")
                positionMs = (positionMs + action.ms).coerceIn(0, if (durationMs > 0) durationMs else Long.MAX_VALUE)
                showTime()
            }
            TvAction.Leave -> leave("Back over the picture")
            // Nothing else to choose here: what plays next and the menus are the TV's own player's
            else -> Unit
        }
        if (key != TvKey.BACK) showOverlay()
        return true
    }

    private fun script(code: String) {
        if (ready) web?.evaluateJavascript(code, null)
    }

    private fun leave(reason: String) {
        if (isFinishing) return
        EventLog.d("tv", "$videoId embedded player closed: $reason")
        finish()
    }

    /** The video does not play in YouTube's player either: the TV player's message, with what went wrong under it. */
    private fun fail(detail: String) {
        if (failed) return
        failed = true
        main.removeCallbacks(notLoaded)
        script("pause()")
        web?.visibility = View.GONE
        overlay.visibility = View.GONE
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val text = TvTexts.refusal(TvRefusal.CANNOT_PLAY_HERE)
        message.text = SpannableStringBuilder(text).apply {
            append("\n\n")
            val start = length
            append(detail)
            setSpan(RelativeSizeSpan(0.55f), start, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
        message.visibility = View.VISIBLE
        EventLog.w("tv", "$videoId not played in the embedded player either: $detail")
    }

    // ---- The line over the picture

    private fun buildOverlay(): LinearLayout = LinearLayout(this).apply {
        setPadding(dp(20), dp(8), dp(20), dp(8))
        background = GradientDrawable().apply {
            cornerRadius = dp(20).toFloat()
            setColor(SCRIM)
        }
        visibility = View.GONE
        timeView = TextView(context).apply {
            setTextColor(Color.WHITE)
            textSize = 18f
            maxLines = 1
        }
        addView(timeView)
    }

    private fun showOverlay() {
        if (failed) return
        showTime()
        overlay.visibility = View.VISIBLE
        main.removeCallbacks(hideOverlay)
        main.postDelayed(hideOverlay, OVERLAY_MS)
    }

    private fun showTime() {
        val time = if (durationMs > 0) "${clock(positionMs)} / ${clock(durationMs)}" else clock(positionMs)
        timeView.text = listOfNotNull(time, TvTexts.paused.takeIf { ready && !playing }, TvTexts.embedded).joinToString("  ·  ")
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()

    companion object {
        private const val EXTRA_VIDEO_ID = "videoId"
        private const val EXTRA_START_MS = "startMs"
        private const val OVERLAY_MS = 3_000L
        /** Above YouTube's progress bar, between its time on the left and its buttons on the right. */
        private const val OVERLAY_BOTTOM_DP = 100
        private const val LOAD_TIMEOUT_MS = 20_000L
        private const val SCRIM = 0xCC000000.toInt()

        /** The screen for [card] from [startMs]; started by the TV's player, which hands its result on to its own caller. */
        fun intent(context: Context, card: TvCardArgs, startMs: Long): Intent = Intent(context, TvEmbedActivity::class.java)
            .putExtra(EXTRA_VIDEO_ID, card.videoId)
            .putExtra(EXTRA_START_MS, startMs)

        private fun clock(ms: Long): String {
            val seconds = ms / 1000
            val h = seconds / 3600
            val m = seconds % 3600 / 60
            val s = seconds % 60
            return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%d:%02d".format(m, s)
        }
    }
}
