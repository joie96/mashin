package com.joie96.mashin.media

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Handler
import android.os.Looper

/** Service-owned focus; UI and remote playback never own local audio focus. */
internal class PlaybackAudioFocus(context: Context, private val onFocusLost: () -> Unit) {
    private val manager = context.getSystemService(AudioManager::class.java)
    private val handler = Handler(Looper.getMainLooper())
    private var activeRequest: AudioFocusRequest? = null
    private val attributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
        .build()

    // Local playback focus lifecycle, confined to the main thread.
    fun acquire(): Boolean {
        if (activeRequest != null) return true
        lateinit var request: AudioFocusRequest
        request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(attributes)
            .setOnAudioFocusChangeListener({ change ->
                // A loss from the detached route can arrive after a new Play request.
                if (activeRequest === request &&
                    (change == AudioManager.AUDIOFOCUS_LOSS || change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT)) {
                    release()
                    onFocusLost()
                }
            }, handler)
            .build()
        if (manager.requestAudioFocus(request) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) return false
        activeRequest = request
        return true
    }

    fun release() {
        val request = activeRequest ?: return
        activeRequest = null
        manager.abandonAudioFocusRequest(request)
    }
}
