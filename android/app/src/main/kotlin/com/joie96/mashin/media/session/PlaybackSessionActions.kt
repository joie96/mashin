package com.joie96.mashin.media.session

import android.os.Bundle
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.CommandButton
import androidx.media3.session.SessionCommand
import com.joie96.mashin.R
import org.json.JSONArray
import org.json.JSONObject

/** Projects Rust-owned action state for both notification and automotive controllers. */
@UnstableApi
internal object PlaybackSessionActions {
    val toggleCurrentItemFavorite = SessionCommand("mashin.toggleCurrentItemFavorite", Bundle.EMPTY)
    val toggleAutoplay = SessionCommand("mashin.toggleAutoplay", Bundle.EMPTY)
    val toggleShuffle = SessionCommand("mashin.toggleShuffle", Bundle.EMPTY)
    val cycleRepeatMode = SessionCommand("mashin.cycleRepeatMode", Bundle.EMPTY)
    val commands = listOf(toggleCurrentItemFavorite, toggleShuffle, cycleRepeatMode)

    // Controller commands are restricted to current-item and transport actions.
    fun request(command: SessionCommand, snapshot: PlaybackSnapshot): PlaybackRequest? = when (command.customAction) {
        toggleCurrentItemFavorite.customAction -> {
            val mediaItem = requireNotNull(snapshot.serializedCurrentMediaItem) { "No current media item to favorite" }
            PlaybackRequest(PlaybackCommandKind.SetUserDataFavorites, JSONObject()
                .put("mediaItems", JSONArray().put(JSONObject(mediaItem)))
                .put("favorite", !snapshot.isCurrentItemFavorite).toString())
        }
        toggleAutoplay.customAction -> PlaybackRequest(PlaybackCommandKind.SetAutoplay,
            JSONObject().put("enabled", !snapshot.isAutoplayEnabled).toString())
        toggleShuffle.customAction -> PlaybackRequest(PlaybackCommandKind.TransportShuffle,
            JSONObject().put("enabled", !snapshot.isShuffleEnabled).toString())
        cycleRepeatMode.customAction -> PlaybackRequest(PlaybackCommandKind.TransportRepeatMode,
            JSONObject().put("mode", when (snapshot.repeatMode) {
                Player.REPEAT_MODE_OFF -> Player.REPEAT_MODE_ALL
                Player.REPEAT_MODE_ALL -> Player.REPEAT_MODE_ONE
                else -> Player.REPEAT_MODE_OFF
            }).toString())
        else -> null
    }

    // The last pending transport intent wins when projection and audio focus change together.
    fun shouldPauseLocalPlayback(snapshot: PlaybackSnapshot, requests: List<PlaybackRequest>): Boolean {
        if (!snapshot.isLocalPlayback) return false
        for (request in requests.asReversed()) {
            when (request.kind) {
                PlaybackCommandKind.TransportPause, PlaybackCommandKind.TransportStop,
                PlaybackCommandKind.SelectRemotePlayer, PlaybackCommandKind.Shutdown,
                PlaybackCommandKind.Logout -> return false
                else -> if (request.canStartPlayback) return true
            }
        }
        return snapshot.hasPlaybackIntent
    }

    // Pending actions overlay the core snapshot in submission order.
    fun projectPendingRequests(snapshot: PlaybackSnapshot, requests: List<PlaybackRequest>): PlaybackSnapshot {
        var projected = projectFavoriteRequests(snapshot, requests)
        for (request in requests) {
            when (request.kind) {
                PlaybackCommandKind.TransportPause -> {
                    // A fast reconnect can send Play before Rust acknowledges the pause.
                    if (projected.isLocalPlayback && projected.hasPlaybackIntent) {
                        projected = projected.copy(status = PlaybackStatus.Paused)
                    }
                    continue
                }
                PlaybackCommandKind.SetAutoplay, PlaybackCommandKind.TransportShuffle,
                PlaybackCommandKind.TransportRepeatMode -> Unit
                else -> continue
            }
            val arguments = try { JSONObject(request.arguments) } catch (_: org.json.JSONException) { continue }
            projected = when (request.kind) {
                PlaybackCommandKind.SetAutoplay -> projected.copy(isAutoplayEnabled = arguments.opt("enabled") as? Boolean ?: continue)
                PlaybackCommandKind.TransportShuffle -> projected.copy(isShuffleEnabled = arguments.opt("enabled") as? Boolean ?: continue)
                PlaybackCommandKind.TransportRepeatMode -> {
                    val mode = arguments.opt("mode") as? Int ?: continue
                    if (mode !in Player.REPEAT_MODE_OFF..Player.REPEAT_MODE_ALL) continue
                    projected.copy(repeatMode = mode)
                }
                else -> continue
            }
        }
        return projected
    }

    fun projectFavoriteRequests(snapshot: PlaybackSnapshot, requests: List<PlaybackRequest>): PlaybackSnapshot {
        val currentItem = snapshot.serializedCurrentMediaItem?.let(::JSONObject) ?: return snapshot
        var isFavorite = snapshot.isCurrentItemFavorite
        for (request in requests) {
            if (request.kind != PlaybackCommandKind.SetUserDataFavorites) continue
            val arguments = try { JSONObject(request.arguments) } catch (_: org.json.JSONException) { continue }
            val items = arguments.optJSONArray("mediaItems") ?: continue
            if (arguments.opt("favorite") !is Boolean) continue
            if ((0 until items.length()).any { index ->
                items.optJSONObject(index)?.let { PlaybackSnapshotMapper.hasSameMediaIdentity(currentItem, it) } == true
            }) isFavorite = arguments.getBoolean("favorite")
        }
        return snapshot.copy(isCurrentItemFavorite = isFavorite)
    }

    // Automotive hosts use the back slot for favorites and keep next available.
    fun buttons(snapshot: PlaybackSnapshot, isAutomotive: Boolean = false): List<CommandButton> = listOfNotNull(
        favoriteButton(snapshot.isCurrentItemFavorite, isAutomotive)
            .setSessionCommand(toggleCurrentItemFavorite)
            .setDisplayName(if (snapshot.isCurrentItemFavorite) "Favorit entfernen" else "Favorit hinzuf\u00fcgen")
            .setEnabled(snapshot.serializedCurrentMediaItem != null)
            .setSlots(if (isAutomotive) CommandButton.SLOT_BACK else CommandButton.SLOT_BACK_SECONDARY,
                CommandButton.SLOT_OVERFLOW)
            .build(),
        if (isAutomotive) customButton(if (snapshot.isAutoplayEnabled) R.drawable.ic_autoplay_on else R.drawable.ic_autoplay_off)
            .setSessionCommand(toggleAutoplay)
            .setDisplayName(if (snapshot.isAutoplayEnabled) "Autoplay ausschalten" else "Autoplay einschalten")
            .setSlots(CommandButton.SLOT_FORWARD_SECONDARY, CommandButton.SLOT_OVERFLOW)
            .build() else null,
        shuffleButton(snapshot.isShuffleEnabled, isAutomotive)
            .setSessionCommand(toggleShuffle)
            .setDisplayName(if (snapshot.isShuffleEnabled) "Zufallsmodus ausschalten" else "Zufallsmodus einschalten")
            .apply {
                if (isAutomotive) setSlots(CommandButton.SLOT_OVERFLOW)
                else setSlots(CommandButton.SLOT_FORWARD_SECONDARY, CommandButton.SLOT_OVERFLOW)
            }
            .build(),
        repeatButton(snapshot.repeatMode, isAutomotive)
            .setSessionCommand(cycleRepeatMode)
            .setDisplayName(when (snapshot.repeatMode) {
                Player.REPEAT_MODE_ALL -> "Wiederholung: Alle"
                Player.REPEAT_MODE_ONE -> "Wiederholung: Ein Titel"
                else -> "Wiederholung: Aus"
            })
            .setSlots(CommandButton.SLOT_OVERFLOW)
            .build(),
    )

    // Auto gets tintable silhouettes. Other controllers keep their standard Media3 icons.
    private fun favoriteButton(isFavorite: Boolean, isAutomotive: Boolean): CommandButton.Builder = when {
        !isFavorite -> CommandButton.Builder(CommandButton.ICON_HEART_UNFILLED)
        isAutomotive -> customButton(R.drawable.ic_favorite_checked)
        else -> CommandButton.Builder(CommandButton.ICON_HEART_FILLED)
    }

    private fun shuffleButton(isEnabled: Boolean, isAutomotive: Boolean): CommandButton.Builder =
        if (isAutomotive) customButton(if (isEnabled) R.drawable.shuffle_on else R.drawable.shuffle)
        else CommandButton.Builder(if (isEnabled) CommandButton.ICON_SHUFFLE_ON else CommandButton.ICON_SHUFFLE_OFF)

    private fun repeatButton(mode: Int, isAutomotive: Boolean): CommandButton.Builder = when (mode) {
        Player.REPEAT_MODE_ALL -> if (isAutomotive) customButton(R.drawable.repeat_on)
            else CommandButton.Builder(CommandButton.ICON_REPEAT_ALL)
        Player.REPEAT_MODE_ONE -> if (isAutomotive) customButton(R.drawable.repeat_one_on)
            else CommandButton.Builder(CommandButton.ICON_REPEAT_ONE)
        else -> if (isAutomotive) customButton(R.drawable.repeat)
            else CommandButton.Builder(CommandButton.ICON_REPEAT_OFF)
    }

    private fun customButton(@androidx.annotation.DrawableRes iconResId: Int): CommandButton.Builder =
        CommandButton.Builder(CommandButton.ICON_UNDEFINED).setCustomIconResId(iconResId)
}
