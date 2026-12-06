package com.joie96.mashin

import android.content.Intent
import androidx.media3.common.util.UnstableApi
import com.joie96.mashin.flutter.DeviceInfoChannel
import com.joie96.mashin.flutter.AppUpdateChannel
import io.flutter.embedding.engine.FlutterEngine

@UnstableApi
class MainActivity : PlaybackActivity() {
    private var deviceInfoChannel: DeviceInfoChannel? = null
    private var appUpdateChannel: AppUpdateChannel? = null

    // Mobile-specific UI channels.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        deviceInfoChannel = DeviceInfoChannel(flutterEngine.dartExecutor.binaryMessenger)
        appUpdateChannel = AppUpdateChannel(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    // Permission-screen results belong to the update channel, not playback.
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (appUpdateChannel?.onActivityResult(requestCode) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        deviceInfoChannel?.disconnect()
        deviceInfoChannel = null
        appUpdateChannel?.disconnect()
        appUpdateChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}