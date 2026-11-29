package app.sapoche.tv

import android.app.Activity
import android.app.UiModeManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.speech.RecognizerIntent
import app.sapoche.EventLog
import app.sapoche.SapocheApp
import app.sapoche.core.tv.TvEndpoint
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.IOException

/**
 * The channel `app.sapoche/tv`, between the TV's Flutter screens and the TV's native side. It is separate from
 * `SapocheBridge` and does not touch the music player. Failures reach Dart as `PlatformException(code: "network" |
 * "youtube")`: the first when YouTube cannot be reached, the second when it answered with something unusable.
 *
 * Signing in (see [TvAccount]): `signInStart` answers `{userCode, verificationUrl, expiresIn, interval}`; `signInWait`
 * answers "approved" | "expired" | "denied" | "cancelled" once the wait ends; `signInCancel` ends it; `account` answers
 * `{signedIn}` and nothing more; `signOut`. No token or device code ever crosses this channel.
 */
class TvBridge(private val activity: FlutterActivity, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    /** Waits for the player to close; answers the id of the last video played, or null. */
    private var playerClosed: CompletableDeferred<String?>? = null

    /** Waits for the speech recognizer to close; answers what was said, or null. */
    private var spoken: CompletableDeferred<String?>? = null

    init {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        scope.launch {
            try {
                result.success(handle(call))
            } catch (e: CancellationException) {
                throw e
            } catch (e: IOException) {
                EventLog.d("tv", "${call.method} failed: ${e.javaClass.simpleName}: ${e.message}")
                result.error("network", e.message ?: e.javaClass.simpleName, null)
            } catch (e: Exception) {
                EventLog.d("tv", "${call.method} failed: ${e.javaClass.simpleName}: ${e.message}")
                result.error("youtube", e.message ?: e.javaClass.simpleName, null)
            }
        }
    }

    private suspend fun handle(call: MethodCall): Any? {
        return when (call.method) {
            "isTv" -> isTv()
            "home" -> TvJson.page(io { SapocheApp.tv.home() })
            "search" -> TvJson.page(io { SapocheApp.tv.search(call.argument<String>("query").orEmpty()) })
            "more" -> {
                // The endpoint the token came from (TvShelf.moreFrom): a channel's token is turned away by search
                val from = TvEndpoint.valueOf(call.argument<String>("from") ?: throw IllegalArgumentException("more without from"))
                TvJson.shelves(io { SapocheApp.tv.more(call.argument<String>("token").orEmpty(), from) })
            }
            "channel" -> TvJson.channel(io { SapocheApp.tv.channel(call.argument<String>("id").orEmpty()) })
            "watch" -> TvJson.watch(io { SapocheApp.tv.watch(call.argument<String>("videoId").orEmpty()) })
            "signInStart" -> TvJson.signInCode(SapocheApp.tvAccount.start())
            "signInWait" -> SapocheApp.tvAccount.await()
            "signInCancel" -> {
                SapocheApp.tvAccount.cancel()
                null
            }
            "account" -> mapOf("signedIn" to SapocheApp.tvAccount.signedIn())
            "signOut" -> {
                SapocheApp.tvAccount.signOut()
                null
            }
            "subscriptions" -> TvJson.page(io { SapocheApp.tv.subscriptions() })
            "history" -> TvJson.page(io { SapocheApp.tv.history() })
            "library" -> TvJson.page(io { SapocheApp.tv.library() })
            "watchLater" -> TvJson.page(io { SapocheApp.tv.watchLater() })
            "liked" -> TvJson.page(io { SapocheApp.tv.liked() })
            "playlist" -> TvJson.playlist(io { SapocheApp.tv.playlist(call.argument<String>("id").orEmpty()) })
            "page" -> TvJson.page(io { SapocheApp.tv.page(call.argument<String>("id").orEmpty()) })
            "suggest" -> suggest(call.argument<String>("query").orEmpty())
            "voiceSupported" -> voiceSupported()
            // The interface chosen in Settings changed which one shows: the screen starts again from the beginning and the
            // Dart side picks it as it does when the app opens. After the answer, so the call returns first.
            "reopenInterface" -> {
                activity.window.decorView.post { activity.recreate() }
                null
            }
            "voiceSearch" -> voiceSearch()
            "play" -> play(call)
            "videoCeiling" -> activity.getSharedPreferences("sapoche", Context.MODE_PRIVATE).getInt(CEILING_PREF, 0)
            "setVideoCeiling" -> {
                val height = (call.argument<Number>("height") ?: 0).toInt().coerceAtLeast(0)
                activity.getSharedPreferences("sapoche", Context.MODE_PRIVATE).edit().putInt(CEILING_PREF, height).apply()
                null
            }
            else -> throw IllegalArgumentException("Unknown TV method ${call.method}")
        }
    }

    private suspend fun <T> io(block: suspend () -> T): T = withContext(Dispatchers.IO) { block() }

    private fun isTv(): Boolean {
        val modes = activity.getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
        return modes?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
            activity.packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
    }

    /** Completions of a half-typed search; empty when YouTube cannot be reached, since they are only a help. */
    private suspend fun suggest(query: String): List<String> {
        if (query.isBlank()) return emptyList()
        return try {
            io { SapocheApp.resolver.suggest(query.trim()) }.take(SUGGESTION_LIMIT)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            emptyList()
        }
    }

    /** Whether the system has a speech recognizer to open. */
    private fun voiceSupported(): Boolean =
        Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).resolveActivity(activity.packageManager) != null

    /** Opens the system's speech recognizer in the app's language; null when there is none or it was cancelled. */
    private suspend fun voiceSearch(): String? {
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE, if (SapocheApp.language.value == "vi") "vi-VN" else "en-US")
            .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
        if (intent.resolveActivity(activity.packageManager) == null) return null
        spoken?.complete(null)
        val answer = CompletableDeferred<String?>()
        spoken = answer
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, VOICE_REQUEST)
        } catch (e: Exception) {
            spoken = null
            return null
        }
        return answer.await()
    }

    /** Opens the player on a card; answers when it closes, with the id of the last video it played. */
    private suspend fun play(call: MethodCall): String {
        val videoId = call.argument<String>("videoId").orEmpty()
        val card = TvCardArgs(
            videoId,
            call.argument<String>("kind") ?: "VIDEO",
            call.argument<String>("title").orEmpty(),
            call.argument<String>("channel"),
        )
        // One player at a time: a second call while one is open or opening (two quick OKs) starts nothing and answers at
        // once with the card's id, which the screens take as "nothing to do"
        if (playerClosed != null) {
            EventLog.d("tv", "$videoId not played: a player is open already")
            return videoId
        }
        val closed = CompletableDeferred<String?>()
        playerClosed = closed
        try {
            TvPlayerActivity.start(activity, card)
        } catch (e: Exception) {
            // Never opened: nothing will close it, and the next card must still be able to play
            playerClosed = null
            throw e
        }
        return closed.await() ?: videoId
    }

    /** An activity this bridge started closed. Called by MainActivity beside the bridge of the music screens. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        when (requestCode) {
            TvPlayerActivity.REQUEST_CODE -> {
                val id = data?.getStringExtra(TvPlayerActivity.RESULT_VIDEO_ID)
                playerClosed?.complete(id)
                playerClosed = null
            }
            VOICE_REQUEST -> {
                val said = if (resultCode == Activity.RESULT_OK) {
                    data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()?.takeIf { it.isNotBlank() }
                } else {
                    null
                }
                spoken?.complete(said)
                spoken = null
            }
        }
    }

    fun dispose() {
        playerClosed?.complete(null)
        spoken?.complete(null)
        playerClosed = null
        spoken = null
        scope.cancel()
    }

    internal companion object {
        /** The TV's own ceiling for the picture in the "sapoche" preferences; 0 is Auto, the display's height. */
        const val CEILING_PREF = "tv_video_height"
        const val CHANNEL = "app.sapoche/tv"
        const val VOICE_REQUEST = 0x7E2
        const val SUGGESTION_LIMIT = 8
    }
}
