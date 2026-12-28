package com.joie96.mashin.media

import android.media.AudioManager
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class PlaybackAudioFocusTest {
    // Audio focus is scoped to the current uninterrupted playback session.
    @Test
    fun lateLossFromDisconnectedRouteCannotPauseANewStart() {
        val context = RuntimeEnvironment.getApplication()
        val manager = shadowOf(context.getSystemService(AudioManager::class.java))
        var pauses = 0
        val focus = PlaybackAudioFocus(context) { pauses++ }
        assertTrue(focus.acquire())
        val previous = manager.lastAudioFocusRequest.listener
        focus.release()
        assertTrue(focus.acquire())
        previous.onAudioFocusChange(AudioManager.AUDIOFOCUS_LOSS)
        assertEquals(0, pauses)
        assertNotSame(previous, manager.lastAudioFocusRequest.listener)
        manager.lastAudioFocusRequest.listener.onAudioFocusChange(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT)
        assertEquals(1, pauses)
    }

    @Test
    fun deniedFocusCanBeRetriedAndReleased() {
        val context = RuntimeEnvironment.getApplication()
        val manager = context.getSystemService(AudioManager::class.java)
        val focus = PlaybackAudioFocus(context) {}
        shadowOf(manager).setNextFocusRequestResponse(AudioManager.AUDIOFOCUS_REQUEST_FAILED)
        assertFalse(focus.acquire())
        shadowOf(manager).setNextFocusRequestResponse(AudioManager.AUDIOFOCUS_REQUEST_GRANTED)
        assertTrue(focus.acquire())
        focus.release()
        assertNotNull(shadowOf(manager).lastAbandonedAudioFocusRequest)
    }
}
