package com.joie96.mashin

import android.os.Bundle
import androidx.media3.common.util.UnstableApi
import com.joie96.mashin.core.RustCoreBridge
import com.joie96.mashin.flutter.FlutterPlaybackChannel
import com.joie96.mashin.media.PlaybackSessionLifecycle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

@UnstableApi
abstract class PlaybackActivity : FlutterActivity() {
    private var playbackChannel: FlutterPlaybackChannel? = null

    // Dart can read native settings before the playback service has bound.
    override fun onCreate(savedInstanceState: Bundle?) {
        RustCoreBridge.initializeCore(applicationContext)
        super.onCreate(savedInstanceState)
        PlaybackSessionLifecycle.shared.attachActivity(this)
    }

    override fun onDestroy() {
        super.onDestroy()
        PlaybackSessionLifecycle.shared.detachActivity(this, isChangingConfigurations, isFinishing)
    }

    // Flutter connects to the playback service, which owns the native session.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        playbackChannel = FlutterPlaybackChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }

    // Revoke FFI callbacks before engine destruction or service disconnect can emit events.
    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        RustCoreBridge.unregisterFlutterEventCallback()
        playbackChannel?.disconnect()
        playbackChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}