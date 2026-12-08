package com.joie96.mashin

import android.content.Intent
import androidx.media3.common.util.UnstableApi
import com.joie96.mashin.media.notification.PlaybackNotificationProvider
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

@UnstableApi
class TvActivity : PlaybackActivity() {
	private var playerLaunchChannel: EventChannel? = null
	private var playerLaunchEvents: EventChannel.EventSink? = null
	private var hasPendingPlayerLaunch = false

	// Keep cold and warm media-session launches until Dart is listening.
	override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
		super.configureFlutterEngine(flutterEngine)
		handlePlayerLaunch(intent)
		playerLaunchChannel = EventChannel(flutterEngine.dartExecutor.binaryMessenger, "mashin/tv_player_launch").also {
			it.setStreamHandler(object : EventChannel.StreamHandler {
				override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
					playerLaunchEvents = events
					publishPlayerLaunch()
				}

				override fun onCancel(arguments: Any?) {
					playerLaunchEvents = null
				}
			})
		}
	}

	override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
		playerLaunchChannel?.setStreamHandler(null)
		playerLaunchChannel = null
		playerLaunchEvents = null
		super.cleanUpFlutterEngine(flutterEngine)
	}

	override fun onNewIntent(intent: Intent) {
		super.onNewIntent(intent)
		handlePlayerLaunch(intent)
	}

	// The launcher intent and playback controls do not request navigation.
	private fun handlePlayerLaunch(intent: Intent?) {
		if (intent?.action != PlaybackNotificationProvider.ACTION_OPEN_TV_PLAYER) return
		hasPendingPlayerLaunch = true
		publishPlayerLaunch()
	}

	private fun publishPlayerLaunch() {
		val events = playerLaunchEvents ?: return
		if (!hasPendingPlayerLaunch) return
		hasPendingPlayerLaunch = false
		events.success(null)
	}
}