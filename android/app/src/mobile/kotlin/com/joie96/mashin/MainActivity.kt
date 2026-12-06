package com.joie96.mashin

import androidx.media3.common.util.UnstableApi
import com.joie96.mashin.flutter.DeviceInfoChannel
import io.flutter.embedding.engine.FlutterEngine

@UnstableApi
class MainActivity : PlaybackActivity() {
    private var deviceInfoChannel: DeviceInfoChannel? = null

    // Mobile-specific UI channels.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        deviceInfoChannel = DeviceInfoChannel(flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        deviceInfoChannel?.disconnect()
        deviceInfoChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}