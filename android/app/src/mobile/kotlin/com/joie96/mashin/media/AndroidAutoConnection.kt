package com.joie96.mashin.media

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioManager
import androidx.car.app.connection.CarConnection
import androidx.core.content.ContextCompat
import androidx.lifecycle.LiveData
import androidx.lifecycle.Observer

/** Watches projection for the lifetime of the service, independent of individual media browsers. */
internal class AndroidAutoConnection(
    private val context: Context,
    private val onDisconnected: () -> Unit,
    private val connectionType: LiveData<Int> = CarConnection(context).type,
) : AutoCloseable {
    private var isProjecting = false
    private val connectionObserver = Observer<Int> { type ->
        val wasProjecting = isProjecting
        isProjecting = type == CarConnection.CONNECTION_TYPE_PROJECTION
        if (wasProjecting && !isProjecting) onDisconnected()
    }

    // A brief cable interruption can restore projection before the asynchronous query returns.
    private val routeReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (isProjecting && intent.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) onDisconnected()
        }
    }

    // Both callbacks run on the playback service's main thread.
    init {
        connectionType.observeForever(connectionObserver)
        ContextCompat.registerReceiver(context, routeReceiver,
            IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY), ContextCompat.RECEIVER_NOT_EXPORTED)
    }

    override fun close() {
        connectionType.removeObserver(connectionObserver)
        context.unregisterReceiver(routeReceiver)
    }
}
