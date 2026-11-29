package app.sapoche

import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterShellArgs

class MainActivity : FlutterActivity() {

    private var bridge: SapocheBridge? = null
    private var tvBridge: app.sapoche.tv.TvBridge? = null
    private var tubeBridge: app.sapoche.tube.TubeBridge? = null

    /**
     * Impeller needs Vulkan 1.1; without it it draws with OpenGL ES, and there the first frame compiles its pipelines for
     * half a second with the UI thread waiting (measured on a phone-sized emulator: the app opens in 0.75 s with Skia,
     * 1.2 s with Impeller). Those phones use Skia, which is still in the engine.
     */
    override fun getFlutterShellArgs(): FlutterShellArgs = super.getFlutterShellArgs().also { args ->
        if (!Heat.hasVulkan11(this)) {
            args.add("--enable-impeller=false")
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bridge = SapocheBridge(this, flutterEngine.dartExecutor.binaryMessenger, flutterEngine.renderer).also { it.onLink(takeLink(intent)); it.onOpenChat(intent) }
        tvBridge = app.sapoche.tv.TvBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        tubeBridge = app.sapoche.tube.TubeBridge(this, flutterEngine.dartExecutor.binaryMessenger, flutterEngine.renderer)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        bridge?.onLink(takeLink(intent))
        bridge?.onOpenChat(intent)
    }

    /**
     * The link an intent carries, handed on once: the activity keeps its intent through recreate() (the switch between the
     * phone and TV interfaces), which must not show the link's prompt again. Like the chat to open, it is removed once read.
     */
    private fun takeLink(intent: Intent?): Uri? = intent?.data?.also { intent.data = null }

    @Deprecated("The file picker answers through the framework callback")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        bridge?.onActivityResult(requestCode, resultCode, data)
        tvBridge?.onActivityResult(requestCode, resultCode, data)
    }

    @Deprecated("The permission dialog answers through the framework callback")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        @Suppress("DEPRECATION")
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        SapocheApp.deviceMusic.onPermissionResult(requestCode)
        bridge?.onNoticePermission(requestCode, grantResults)
    }

    /** Rotation and other changes are handled here without recreating the activity; note when they happen. */
    override fun onConfigurationChanged(newConfig: Configuration) {
        EventLog.d("ui", "configuration changed: orientation=${newConfig.orientation} size=${newConfig.screenWidthDp}x${newConfig.screenHeightDp}dp")
        super.onConfigurationChanged(newConfig)
    }

    override fun onStart() {
        super.onStart()
        tubeBridge?.onStart()
    }

    override fun onResume() {
        super.onResume()
        EventLog.k("app", "on the screen")
        bridge?.setVisible(true)
    }

    override fun onPause() {
        // In the small window over other apps the picture is still seen
        if (!isInPictureInPictureMode) bridge?.setVisible(false)
        EventLog.k("app", "left the screen")
        EventLog.flush()
        super.onPause()
    }

    override fun onStop() {
        // The small window was closed, or the app left while in it
        bridge?.setVisible(false)
        // A YouTube video does not go on unseen
        tubeBridge?.onStop()
        super.onStop()
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        bridge?.onUserLeaveHint()
        tubeBridge?.onUserLeaveHint()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        bridge?.onPictureInPictureChanged(isInPictureInPictureMode)
        tubeBridge?.onPictureInPictureChanged()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        bridge?.dispose()
        bridge = null
        tvBridge?.dispose()
        tvBridge = null
        tubeBridge?.dispose()
        tubeBridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
