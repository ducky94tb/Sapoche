package app.sapoche.tube

import android.app.Activity
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.os.Build
import android.util.Rational
import androidx.annotation.RequiresApi
import app.sapoche.EventLog
import app.sapoche.PictureInPicture
import app.sapoche.R

/**
 * The small window of the YouTube mode: while a video plays in the app's own player, leaving the app (home, another app)
 * moves the picture into it, where it plays on with a play / pause button. From Android 12 the system opens it by itself
 * ([offer]); before, [onUserLeaveHint] does. A video YouTube's embedded player plays, or one that does not play, is not
 * offered: the window would show nothing.
 */
class TubePip(private val activity: Activity, private val toggle: () -> Unit) {

    val supported: Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
        activity.packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    private var offered = false
    private var playing = false
    private var aspect = Rational(16, 9)
    private var receiver: BroadcastReceiver? = null

    val active: Boolean get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && activity.isInPictureInPictureMode

    /** What the player says now: whether a video is there to be shown in the window, whether it plays, its size. */
    fun offer(video: Boolean, playing: Boolean, width: Int, height: Int) {
        if (!supported) return
        val changed = video != offered || playing != this.playing
        offered = video
        this.playing = playing
        if (width > 0 && height > 0) aspect = PictureInPicture.fit(width, height)
        if (!changed && !active) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            listen()
            runCatching { activity.setPictureInPictureParams(params()) }
                .onFailure { EventLog.d("tube", "small window settings refused: ${it.message}") }
        }
    }

    /** The person leaves the app. From Android 12 the system opens the window by itself. */
    fun onUserLeaveHint() {
        if (!offered || Build.VERSION.SDK_INT < Build.VERSION_CODES.O || Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) return
        runCatching { activity.enterPictureInPictureMode(params()) }
            .onFailure { EventLog.d("tube", "small window refused: ${it.message}") }
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun params(): PictureInPictureParams {
        val intent = Intent(ACTION_TOGGLE).setPackage(activity.packageName)
        val pending = PendingIntent.getBroadcast(activity, 0, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val label = if (playing) "Pause" else "Play"
        val icon = Icon.createWithResource(activity, if (playing) R.drawable.ic_widget_pause else R.drawable.ic_widget_play)
        return PictureInPictureParams.Builder()
            .setAspectRatio(aspect)
            .setActions(listOf(RemoteAction(icon, label, label, pending)))
            .apply {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    setAutoEnterEnabled(offered)
                    setSeamlessResizeEnabled(true)
                }
            }
            .build()
    }

    /** The window's play / pause button comes back to the app as a broadcast of its own. */
    private fun listen() {
        if (receiver != null) return
        val r = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                if (intent.action == ACTION_TOGGLE) toggle()
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            activity.registerReceiver(r, IntentFilter(ACTION_TOGGLE), Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            activity.registerReceiver(r, IntentFilter(ACTION_TOGGLE))
        }
        receiver = r
    }

    fun dispose() {
        receiver?.let { runCatching { activity.unregisterReceiver(it) } }
        receiver = null
    }

    private companion object {
        const val ACTION_TOGGLE = "app.sapoche.tube.PIP_TOGGLE"
    }
}
