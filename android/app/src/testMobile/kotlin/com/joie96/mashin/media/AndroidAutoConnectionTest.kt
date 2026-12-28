package com.joie96.mashin.media

import android.content.Intent
import android.media.AudioManager
import android.os.Looper
import androidx.car.app.connection.CarConnection
import androidx.lifecycle.MutableLiveData
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class AndroidAutoConnectionTest {
    private val context = RuntimeEnvironment.getApplication()
    private val connectionType = MutableLiveData(CarConnection.CONNECTION_TYPE_NOT_CONNECTED)

    // Projection transitions request pauses only, even when reconnected immediately.
    @Test
    fun onlyLosingProjectionSignalsDisconnection() {
        var losses = 0
        AndroidAutoConnection(context, { losses++ }, connectionType).use {
            connectionType.value = CarConnection.CONNECTION_TYPE_PROJECTION
            connectionType.value = CarConnection.CONNECTION_TYPE_PROJECTION
            assertEquals(0, losses)
            connectionType.value = CarConnection.CONNECTION_TYPE_NOT_CONNECTED
            assertEquals(1, losses)
            connectionType.value = CarConnection.CONNECTION_TYPE_NOT_CONNECTED
            connectionType.value = CarConnection.CONNECTION_TYPE_PROJECTION
            assertEquals(1, losses)
        }
        assertFalse(connectionType.hasObservers())
    }

    @Test
    fun routeLossIsObservedOnlyDuringProjectionAndBeforeClose() {
        var losses = 0
        fun loseRoute() {
            context.sendBroadcast(Intent(AudioManager.ACTION_AUDIO_BECOMING_NOISY))
            shadowOf(Looper.getMainLooper()).idle()
        }
        AndroidAutoConnection(context, { losses++ }, connectionType).use {
            loseRoute()
            assertEquals(0, losses)
            connectionType.value = CarConnection.CONNECTION_TYPE_PROJECTION
            loseRoute()
            assertEquals(1, losses)
        }
        loseRoute()
        assertEquals(1, losses)
    }
}
