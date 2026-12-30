package com.joie96.mashin.media.session

import android.content.Intent
import android.media.session.PlaybackState
import android.os.Bundle
import android.os.Looper
import android.service.media.MediaBrowserService
import androidx.media3.common.Player
import androidx.media3.session.MediaLibraryService
import androidx.media3.session.MediaSession
import androidx.media3.session.SessionResult
import androidx.media3.session.legacy.MediaMetadataCompat
import androidx.media3.session.legacy.MediaSessionCompat
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import com.joie96.mashin.R
import com.joie96.mashin.media.library.MediaLibraryBrowser
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.LooperMode
import org.robolectric.util.ReflectionHelpers

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
@LooperMode(LooperMode.Mode.PAUSED)
class PlaybackSessionsTest {
    // Exercise Media3's real legacy bind and notification controllers without starting Rust.
    class TestService : MediaLibraryService() {
        internal lateinit var playback: PlaybackSessions

        override fun onGetSession(controllerInfo: MediaSession.ControllerInfo) = playback.sessionFor(controllerInfo)

        override fun onUpdateNotificationAsync(session: MediaSession, startInForegroundRequired: Boolean): ListenableFuture<Void?> =
            Futures.immediateVoidFuture()
    }

    @Test
    fun legacyAutoAndPhonePublishDifferentActionsForTheSamePlayer() {
        val serviceController = Robolectric.buildService(TestService::class.java).create()
        val service = serviceController.get()
        val browser = MediaLibraryBrowser(service) { Futures.immediateVoidFuture() }
        val player = RustSessionPlayer({ Futures.immediateVoidFuture() }, browser::startPlayback, browser::resolveLibraryMediaItem)
        var snapshot = PlaybackSnapshot.empty().copy(serializedCurrentMediaItem = "{}")
        val requests = mutableListOf<PlaybackRequest>()
        val callback = PlaybackSessionCallback(service.packageName, browser, { snapshot }) { request ->
            requests.add(request)
            Futures.immediateFuture(SessionResult(SessionResult.RESULT_SUCCESS))
        }
        val playback = PlaybackSessions(service, player, browser.trackMenuButton, null, callback)
        service.playback = playback
        val phone = playback.notificationSession
        val main = shadowOf(Looper.getMainLooper())
        try {
            assertEquals(listOf(phone), service.sessions)
            val app = MediaSession.ControllerInfo.createTestOnlyControllerInfo(service.packageName, 1, 1000, 1, 1, true, Bundle.EMPTY, true)
            assertSame(phone, playback.sessionFor(app))
            assertNotNull(service.onBind(Intent(MediaBrowserService.SERVICE_INTERFACE)))
            main.idle()
            val legacy = service.sessions.single { it !== phone }
            assertNotSame(phone.platformToken, legacy.platformToken)
            assertSame(player, legacy.player)
            assertSame(player, phone.player)
            val auto = MediaSession.ControllerInfo.createTestOnlyControllerInfo("com.google.android.projection.gearhead",
                2, 1001, MediaSession.ControllerInfo.LEGACY_CONTROLLER_VERSION, 0, true, Bundle.EMPTY, true)
            assertSame(legacy, playback.sessionFor(auto))
            assertEquals(platformState(phone).customActions.map { it.action }, platformState(legacy).customActions.map { it.action })
            callback.onConnect(legacy, auto)
            main.idle()
            val off = platformState(legacy)
            assertEquals(listOf(PlaybackSessionActions.toggleCurrentItemFavorite, PlaybackSessionActions.toggleAutoplay,
                PlaybackSessionActions.toggleShuffle, PlaybackSessionActions.cycleRepeatMode).map { it.customAction },
                off.customActions.map { it.action })
            assertEquals(0L, off.actions and PlaybackState.ACTION_SKIP_TO_PREVIOUS)
            assertTrue(off.actions and PlaybackState.ACTION_SKIP_TO_NEXT != 0L)
            assertEquals(PlaybackSessionActions.buttons(snapshot).first().iconResId, off.customActions.first().icon)
            callback.onCustomCommand(legacy, auto, PlaybackSessionActions.toggleAutoplay, Bundle.EMPTY).get()
            assertEquals(PlaybackCommandKind.SetAutoplay, requests.single().kind)

            snapshot = snapshot.copy(isCurrentItemFavorite = true, isAutoplayEnabled = true,
                isShuffleEnabled = true, repeatMode = Player.REPEAT_MODE_ONE)
            playback.updateButtons()
            main.idle()
            assertEquals(listOf(R.drawable.ic_favorite_checked, R.drawable.ic_autoplay_on, R.drawable.shuffle_on,
                R.drawable.repeat_one_on), platformState(legacy).customActions.map { it.icon })
            val standard = platformState(phone)
            assertTrue(standard.actions and PlaybackState.ACTION_SKIP_TO_PREVIOUS != 0L)
            assertTrue(standard.actions and PlaybackState.ACTION_SKIP_TO_NEXT != 0L)
            assertEquals(PlaybackSessionActions.commands.map { it.customAction }, standard.customActions.map { it.action })
            assertEquals(PlaybackSessionActions.buttons(snapshot).map { it.iconResId }, standard.customActions.map { it.icon })
            playback.onLegacyBrowserUnbound()
            main.idle()
            assertEquals(standard.customActions.map { it.icon }, platformState(legacy).customActions.map { it.icon })
            callback.onConnect(legacy, auto)
            main.idle()
            assertEquals(4, platformState(legacy).customActions.size)
            assertFalse(platformState(phone).customActions.any { it.action == PlaybackSessionActions.toggleAutoplay.customAction })
        } finally {
            playback.close()
            player.release()
            browser.close()
            serviceController.destroy()
        }
        assertTrue(service.sessions.isEmpty())
    }

    @Test
    fun coldLegacyBindPublishesTheRestoredTitleAsPausedWithoutStartingPlayback() {
        val serviceController = Robolectric.buildService(TestService::class.java).create()
        val service = serviceController.get()
        val browser = MediaLibraryBrowser(service) { Futures.immediateVoidFuture() }
        val requests = mutableListOf<PlaybackRequest>()
        val player = RustSessionPlayer({ request ->
            requests.add(request)
            Futures.immediateVoidFuture()
        }, browser::startPlayback, browser::resolveLibraryMediaItem)
        val callback = PlaybackSessionCallback(service.packageName, browser) {
            error("Unexpected custom command: $it")
        }
        val playback = PlaybackSessions(service, player, browser.trackMenuButton, null, callback)
        service.playback = playback
        val main = shadowOf(Looper.getMainLooper())
        try {
            assertNotNull(service.onBind(Intent(MediaBrowserService.SERVICE_INTERFACE)))
            main.idle()
            val legacy = service.sessions.single { it !== playback.notificationSession }
            assertEquals(PlaybackState.STATE_NONE, platformState(legacy).state)

            val queue = JSONObject("""{"currentIndex":1,"items":[
                {"queue_item_id":"first","name":"First"},
                {"queue_item_id":"second","name":"Restored title","duration":60}
            ]}""")
            val state = JSONObject("""{"activeMode":"local","playbackState":"idle",
                "currentQueueItemId":"second","currentIndex":1,"positionMillis":12500}""")
            player.updateState(PlaybackSnapshotMapper.fromPlayerState(state, queue))
            main.idle()

            val published = platformState(legacy)
            assertEquals(PlaybackState.STATE_PAUSED, published.state)
            assertEquals(12_500L, published.position)
            assertEquals(0f, published.playbackSpeed, 0f)
            assertTrue(published.actions and PlaybackState.ACTION_PLAY != 0L)
            val platform = platformSession(legacy)
            val metadata = ReflectionHelpers.getField<MediaMetadataCompat>(platform, "metadata")
            assertEquals("Restored title", metadata.getString(MediaMetadataCompat.METADATA_KEY_TITLE))
            val platformQueue = ReflectionHelpers.getField<List<MediaSessionCompat.QueueItem>>(platform, "queue")
            assertEquals("second", platformQueue.single { it.queueId == published.activeQueueItemId }.description.mediaId)
            assertEquals(PlaybackState.STATE_PAUSED, platformState(playback.notificationSession).state)
            assertTrue(requests.isEmpty())

            player.play()
            assertEquals(listOf(PlaybackRequest(PlaybackCommandKind.TransportPlay)), requests)
        } finally {
            playback.close()
            player.release()
            browser.close()
            serviceController.destroy()
        }
    }

    // Robolectric's MediaController shadow does not relay the session's published PlaybackState.
    private fun platformState(session: MediaSession): PlaybackState {
        val state = ReflectionHelpers.getField<Any>(platformSession(session), "playbackState")
        return ReflectionHelpers.callInstanceMethod(state, "getPlaybackState")
    }

    private fun platformSession(session: MediaSession): Any {
        val impl = ReflectionHelpers.getField<Any>(session, "impl")
        val stub = ReflectionHelpers.getField<Any>(impl, "sessionLegacyStub")
        val compat = ReflectionHelpers.getField<Any>(stub, "sessionCompat")
        return ReflectionHelpers.getField(compat, "impl")
    }
}