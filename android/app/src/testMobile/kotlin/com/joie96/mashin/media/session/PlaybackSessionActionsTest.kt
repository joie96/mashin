package com.joie96.mashin.media.session

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.os.Bundle
import androidx.media3.common.Player
import androidx.media3.session.CommandButton
import androidx.media3.session.SessionCommand
import com.joie96.mashin.R
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class PlaybackSessionActionsTest {
    private val mediaItem = """{"media_type":"track","item_id":"track-1","provider":"library","uri":"library://track/track-1","name":"Track"}"""

    // Projection and focus loss share a single local pause.
    @Test
    fun interruptionRespectsPendingTransportAndRemotePlayback() {
        val playing = PlaybackSnapshot.empty().copy(status = PlaybackStatus.Playing)
        val paused = playing.copy(status = PlaybackStatus.Paused)
        val play = PlaybackRequest(PlaybackCommandKind.TransportPlay)
        val pause = PlaybackRequest(PlaybackCommandKind.TransportPause)
        assertTrue(PlaybackSessionActions.shouldPauseLocalPlayback(playing, emptyList()))
        assertFalse(PlaybackSessionActions.shouldPauseLocalPlayback(paused, emptyList()))
        assertTrue(PlaybackSessionActions.shouldPauseLocalPlayback(paused, listOf(play)))
        assertFalse(PlaybackSessionActions.shouldPauseLocalPlayback(playing, listOf(play, pause)))
        assertFalse(PlaybackSessionActions.shouldPauseLocalPlayback(playing.copy(isLocalPlayback = false), listOf(play)))
        assertFalse(PlaybackSessionActions.shouldPauseLocalPlayback(playing, listOf(PlaybackRequest(PlaybackCommandKind.SelectRemotePlayer))))
    }

    // State-aware icons and canonical command arguments.
    @Test
    fun buttonsReflectFavoriteShuffleAndEveryRepeatMode() {
        val snapshot = PlaybackSnapshot.empty().copy(serializedCurrentMediaItem = mediaItem)
        val buttons = PlaybackSessionActions.buttons(snapshot)
        assertEquals(PlaybackSessionActions.commands, buttons.map { it.sessionCommand })
        assertEquals(listOf(CommandButton.ICON_HEART_UNFILLED, CommandButton.ICON_SHUFFLE_OFF, CommandButton.ICON_REPEAT_OFF),
            buttons.map { it.icon })
        assertTrue(buttons.all { it.isEnabled && it.iconResId != 0 && it.slots.contains(CommandButton.SLOT_OVERFLOW) })
        val enabled = PlaybackSessionActions.buttons(snapshot.copy(isCurrentItemFavorite = true,
            isShuffleEnabled = true, repeatMode = Player.REPEAT_MODE_ALL))
        assertEquals(listOf(CommandButton.ICON_HEART_FILLED, CommandButton.ICON_SHUFFLE_ON, CommandButton.ICON_REPEAT_ALL),
            enabled.map { it.icon })
        assertEquals("Favorit entfernen", enabled.first().displayName)
        assertEquals(CommandButton.ICON_REPEAT_ONE,
            PlaybackSessionActions.buttons(snapshot.copy(repeatMode = Player.REPEAT_MODE_ONE)).last().icon)
        assertFalse(PlaybackSessionActions.buttons(PlaybackSnapshot.empty()).first().isEnabled)
    }

    @Test
    fun automotiveButtonsPlaceFavoriteBeforeAutoplayShuffleAndRepeat() {
        val snapshot = PlaybackSnapshot.empty().copy(serializedCurrentMediaItem = mediaItem)
        val buttons = PlaybackSessionActions.buttons(snapshot, isAutomotive = true)
        assertEquals(listOf(PlaybackSessionActions.toggleCurrentItemFavorite, PlaybackSessionActions.toggleAutoplay,
            PlaybackSessionActions.toggleShuffle, PlaybackSessionActions.cycleRepeatMode), buttons.map { it.sessionCommand })
        assertEquals(CommandButton.SLOT_BACK, buttons.first().slots[0])
        assertEquals(CommandButton.SLOT_FORWARD_SECONDARY, buttons[1].slots[0])
        val enabled = snapshot.copy(isAutoplayEnabled = true)
        assertTrue(buttons[1].iconResId != PlaybackSessionActions.buttons(enabled, isAutomotive = true)[1].iconResId)
        for (state in listOf(snapshot, enabled)) {
            val request = PlaybackSessionActions.request(PlaybackSessionActions.toggleAutoplay, state)!!
            assertEquals(PlaybackCommandKind.SetAutoplay, request.kind)
            assertEquals(!state.isAutoplayEnabled, JSONObject(request.arguments).getBoolean("enabled"))
        }
    }

    @Test
    fun automotiveIconsReflectFavoriteAutoplayShuffleAndAllRepeatModes() {
        val snapshot = PlaybackSnapshot.empty().copy(serializedCurrentMediaItem = mediaItem)
        val off = PlaybackSessionActions.buttons(snapshot, isAutomotive = true)
        assertEquals(CommandButton.ICON_HEART_UNFILLED, off.first().icon)
        assertEquals(listOf(R.drawable.ic_autoplay_off, R.drawable.shuffle, R.drawable.repeat),
            off.drop(1).map { it.iconResId })
        val enabled = snapshot.copy(isCurrentItemFavorite = true, isAutoplayEnabled = true,
            isShuffleEnabled = true, repeatMode = Player.REPEAT_MODE_ALL)
        val on = PlaybackSessionActions.buttons(enabled, isAutomotive = true)
        assertEquals(listOf(R.drawable.ic_favorite_checked, R.drawable.ic_autoplay_on,
            R.drawable.shuffle_on, R.drawable.repeat_on), on.map { it.iconResId })
        assertTrue(on.all { it.icon == CommandButton.ICON_UNDEFINED && it.isEnabled })
        val single = PlaybackSessionActions.buttons(enabled.copy(repeatMode = Player.REPEAT_MODE_ONE), isAutomotive = true)
        assertEquals(R.drawable.repeat_one_on, single.last().iconResId)
    }

    @Test
    @GraphicsMode(GraphicsMode.Mode.NATIVE)
    fun automotiveIconsKeepTheirCutoutsWhenTintedByTheHost() {
        val bitmap = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        fun render(icon: Int) {
            bitmap.eraseColor(Color.TRANSPARENT)
            val drawable = checkNotNull(RuntimeEnvironment.getApplication().getDrawable(icon)).mutate()
            drawable.setBounds(0, 0, bitmap.width, bitmap.height)
            drawable.setTint(Color.WHITE)
            drawable.draw(canvas)
        }
        try {
            for ((off, on, glyphY) in listOf(
                Triple(R.drawable.ic_autoplay_off, R.drawable.ic_autoplay_on, 40),
                Triple(R.drawable.shuffle, R.drawable.shuffle_on, 48),
                Triple(R.drawable.repeat, R.drawable.repeat_on, 24),
            )) {
                render(off)
                assertEquals(Color.TRANSPARENT, bitmap.getPixel(12, 12))
                assertEquals(Color.WHITE, bitmap.getPixel(48, glyphY))
                render(on)
                assertEquals(Color.WHITE, bitmap.getPixel(12, 12))
                assertEquals(Color.TRANSPARENT, bitmap.getPixel(48, glyphY))
            }
            render(R.drawable.repeat_one_on)
            assertEquals(Color.WHITE, bitmap.getPixel(12, 12))
            assertEquals(Color.TRANSPARENT, bitmap.getPixel(48, 48))
            render(R.drawable.ic_favorite_checked)
            assertEquals(Color.TRANSPARENT, bitmap.getPixel(12, 12))
            assertEquals(Color.WHITE, bitmap.getPixel(48, 24))
            assertEquals(Color.TRANSPARENT, bitmap.getPixel(52, 50))
        } finally {
            bitmap.recycle()
        }
    }

    @Test
    fun favoriteAndShuffleRequestsToggleTheCanonicalState() {
        for (isEnabled in listOf(false, true)) {
            val snapshot = PlaybackSnapshot.empty().copy(serializedCurrentMediaItem = mediaItem,
                isCurrentItemFavorite = isEnabled, isShuffleEnabled = isEnabled)
            val favorite = PlaybackSessionActions.request(PlaybackSessionActions.toggleCurrentItemFavorite, snapshot)!!
            assertEquals(PlaybackCommandKind.SetUserDataFavorites, favorite.kind)
            val arguments = JSONObject(favorite.arguments)
            assertEquals(!isEnabled, arguments.getBoolean("favorite"))
            assertEquals("track-1", arguments.getJSONArray("mediaItems").getJSONObject(0).getString("item_id"))
            val shuffle = PlaybackSessionActions.request(PlaybackSessionActions.toggleShuffle, snapshot)!!
            assertEquals(PlaybackCommandKind.TransportShuffle, shuffle.kind)
            assertEquals(!isEnabled, JSONObject(shuffle.arguments).getBoolean("enabled"))
        }
        assertNull(PlaybackSessionActions.request(SessionCommand("unknown", Bundle.EMPTY), PlaybackSnapshot.empty()))
    }

    @Test
    fun pendingModesReflectLatestTapUntilCompletionWithoutChangingCoreState() {
        val core = PlaybackSnapshot.empty()
        val actions = listOf(PlaybackSessionActions.toggleAutoplay, PlaybackSessionActions.toggleShuffle,
            PlaybackSessionActions.cycleRepeatMode)
        val pending = actions.map { PlaybackSessionActions.request(it, core)!! }
        val first = PlaybackSessionActions.projectPendingRequests(core, pending)
        assertTrue(first.isAutoplayEnabled)
        assertTrue(first.isShuffleEnabled)
        assertEquals(Player.REPEAT_MODE_ALL, first.repeatMode)
        val more = actions.map { PlaybackSessionActions.request(it, first)!! }
        val latest = PlaybackSessionActions.projectPendingRequests(core, pending + more)
        assertFalse(latest.isAutoplayEnabled)
        assertFalse(latest.isShuffleEnabled)
        assertEquals(Player.REPEAT_MODE_ONE, latest.repeatMode)
        assertEquals(PlaybackSnapshot.empty(), PlaybackSessionActions.projectPendingRequests(core, emptyList()))
    }

    @Test
    fun pendingFavoriteRequestsToggleImmediatelyAndPreserveTheLatestWish() {
        val snapshot = PlaybackSnapshot.empty().copy(serializedCurrentMediaItem = mediaItem)
        val first = PlaybackSessionActions.request(PlaybackSessionActions.toggleCurrentItemFavorite, snapshot)!!
        val added = PlaybackSessionActions.projectFavoriteRequests(snapshot, listOf(first))
        assertTrue(added.isCurrentItemFavorite)
        assertFalse(snapshot.isCurrentItemFavorite)
        assertEquals(CommandButton.ICON_HEART_FILLED, PlaybackSessionActions.buttons(added).first().icon)
        val second = PlaybackSessionActions.request(PlaybackSessionActions.toggleCurrentItemFavorite, added)!!
        assertFalse(JSONObject(second.arguments).getBoolean("favorite"))
        val removed = PlaybackSessionActions.projectFavoriteRequests(snapshot, listOf(first, second))
        assertFalse(removed.isCurrentItemFavorite)
        assertFalse(PlaybackSessionActions.projectFavoriteRequests(snapshot.copy(isCurrentItemFavorite = true), listOf(second)).isCurrentItemFavorite)
        assertFalse(PlaybackSessionActions.projectFavoriteRequests(snapshot, emptyList()).isCurrentItemFavorite)
        assertEquals(CommandButton.ICON_HEART_UNFILLED, PlaybackSessionActions.buttons(removed).first().icon)
    }

    @Test
    fun pendingFavoriteRequestsFollowAliasesButNeverAnotherTrack() {
        val snapshot = PlaybackSnapshot.empty().copy(serializedCurrentMediaItem = mediaItem)
        val alias = JSONObject(mediaItem).put("provider_mappings", org.json.JSONArray()
            .put(JSONObject().put("provider_instance", "source-a").put("item_id", "remote")))
        val request = PlaybackRequest(PlaybackCommandKind.SetUserDataFavorites,
            """{"mediaItems":[{"media_type":"track","provider":"source-a","item_id":"remote"}],"favorite":true}""")
        assertTrue(PlaybackSessionActions.projectFavoriteRequests(snapshot.copy(serializedCurrentMediaItem = alias.toString()), listOf(request)).isCurrentItemFavorite)
        assertFalse(PlaybackSessionActions.projectFavoriteRequests(snapshot, listOf(request)).isCurrentItemFavorite)
        val invalid = request.copy(arguments = "not-json")
        assertEquals(snapshot, PlaybackSessionActions.projectFavoriteRequests(snapshot, listOf(invalid)))
    }

    @Test
    fun repeatCyclesOffAllOneOff() {
        for ((currentMode, nextMode) in listOf(Player.REPEAT_MODE_OFF to Player.REPEAT_MODE_ALL,
            Player.REPEAT_MODE_ALL to Player.REPEAT_MODE_ONE, Player.REPEAT_MODE_ONE to Player.REPEAT_MODE_OFF)) {
            val request = PlaybackSessionActions.request(PlaybackSessionActions.cycleRepeatMode,
                PlaybackSnapshot.empty().copy(repeatMode = currentMode))!!
            assertEquals(PlaybackCommandKind.TransportRepeatMode, request.kind)
            assertEquals(nextMode, JSONObject(request.arguments).getInt("mode"))
        }
    }

    @Test(expected = IllegalArgumentException::class)
    fun favoriteWithoutCurrentItemIsRejected() {
        PlaybackSessionActions.request(PlaybackSessionActions.toggleCurrentItemFavorite, PlaybackSnapshot.empty())
    }
}
