package com.joie96.mashin.media.library

import android.net.Uri
import android.os.Bundle
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.CommandButton
import androidx.media3.session.SessionCommand
import androidx.media3.session.SessionResult
import com.joie96.mashin.R
import com.joie96.mashin.media.session.PlaybackCommandKind
import com.joie96.mashin.media.session.PlaybackRequest
import com.joie96.mashin.media.session.PlaybackSnapshotMapper
import org.json.JSONArray
import org.json.JSONObject

// The fallback also retains the list position when Auto unsubscribes during navigation.
@UnstableApi
internal class TrackContextMenu(
    id: String,
    private val track: MediaItem,
    private val serializedTrack: String,
    private val resourceUri: (Int) -> Uri,
    private val playFromTrack: (() -> PlaybackRequest)? = null,
) {
    companion object {
        private const val MENU_PREFIX = "trackMenu:"
        private const val ACTION_PREFIX = "action:track:"
        // Media3 forwards the Android Auto browse result extras without a public constant for navigation.
        private const val RESULT_BROWSE_NODE = "androidx.media.utils.extras.KEY_CUSTOM_BROWSER_ACTION_RESULT_BROWSE_NODE"
        val openCommand = SessionCommand("mashin.openTrackMenu", Bundle.EMPTY)

        fun button(iconUri: Uri): CommandButton = CommandButton.Builder(CommandButton.ICON_UNDEFINED)
            .setSessionCommand(openCommand)
            .setDisplayName("Weitere Optionen")
            .setCustomIconResId(R.drawable.more_vert)
            .setIconUri(iconUri)
            .build()

        fun isMenu(mediaId: String): Boolean = mediaId.startsWith(MENU_PREFIX)
        fun isAction(mediaId: String): Boolean = mediaId.startsWith(ACTION_PREFIX)
        fun isEdit(mediaId: String): Boolean = mediaId.startsWith("${ACTION_PREFIX}edit:")
    }

    private enum class Action(val key: String, val label: String, val icon: Int) {
        Play("play", "Abspielen", R.drawable.play_arrow),
        PlayFromHere("fromHere", "Ab hier Abspielen", R.drawable.playlist_play),
        Radio("radio", "Radio starten", R.drawable.radio),
        Next("edit:next", "Als Nächstes spielen", R.drawable.play_next),
        Add("edit:add", "Als Letztes spielen", R.drawable.last_page),
        Favorite("edit:favorite", "Favorit hinzufügen", R.drawable.favorite),
        Unfavorite("edit:unfavorite", "Favorit entfernen", R.drawable.favorite_fill1),
    }

    @Volatile private var visibleActions = emptyMap<Action, MediaItem>()
    val itemCount: Int get() = visibleActions.size
    val node: MediaItem = MediaItem.Builder()
        .setMediaId("$MENU_PREFIX$id")
        .setMediaMetadata(MediaMetadata.Builder()
            .setTitle(track.mediaMetadata.title)
            .setArtist(track.mediaMetadata.artist)
            .setArtworkUri(track.mediaMetadata.artworkUri)
            .setIsBrowsable(true)
            .setIsPlayable(false)
            .build())
        .build()

    // The host opens this node via getItem, then requests its children.
    fun navigationResult(): SessionResult = SessionResult(SessionResult.RESULT_SUCCESS, Bundle().apply {
        putString(RESULT_BROWSE_NODE, node.mediaId)
    })

    fun item(mediaId: String): MediaItem? = if (node.mediaId == mediaId) node else
        visibleActions.values.firstOrNull { it.mediaId == mediaId }

    // Media3 shows the selected item while Rust starts playback. Keep the action ID, not the action label.
    fun playbackItem(mediaId: String): MediaItem? {
        if (!isAction(mediaId) || isEdit(mediaId)) return null
        val action = item(mediaId) ?: return null
        return action.buildUpon().setMediaMetadata(track.mediaMetadata.buildUpon()
            .setSupportedCommands(emptyList()).build()).build()
    }

    fun items(userData: JSONObject): List<MediaItem> {
        val track = JSONObject(serializedTrack)
        val favorites = userData.optJSONObject("favorites")?.optJSONArray("tracks")
        val isFavorite = if (favorites == null) track.optBoolean("favorite") else
            (0 until favorites.length()).any { index ->
                favorites.optJSONObject(index)?.let { PlaybackSnapshotMapper.hasSameMediaIdentity(track, it) } == true
            }
        val actions = buildList {
            if (playFromTrack != null) add(Action.PlayFromHere)
            add(Action.Play)
            add(Action.Radio)
            add(Action.Next)
            add(Action.Add)
            add(if (isFavorite) Action.Unfavorite else Action.Favorite)
        }.associateWith { action ->
            MediaItem.Builder()
                .setMediaId(actionId(action))
                .setMediaMetadata(MediaMetadata.Builder()
                    .setTitle(action.label)
                    .setArtworkUri(resourceUri(action.icon))
                    .setIsBrowsable(false)
                    .setIsPlayable(true)
                    .build())
                .build()
        }
        visibleActions = actions
        return actions.values.toList()
    }

    // Only the fallback's first action replaces the normal tap on a track row.
    fun request(mediaId: String): PlaybackRequest? {
        val action = visibleActions.entries.firstOrNull { it.value.mediaId == mediaId }?.key ?: return null
        val arguments = JSONObject().put("mediaItems", JSONArray().put(JSONObject(serializedTrack)))
        return when (action) {
            Action.PlayFromHere -> playFromTrack?.invoke()
            Action.Radio -> PlaybackRequest(PlaybackCommandKind.StartRadio, arguments.toString())
            Action.Favorite, Action.Unfavorite -> PlaybackRequest(PlaybackCommandKind.SetUserDataFavorites,
                arguments.put("favorite", action == Action.Favorite).toString())
            Action.Play, Action.Next, Action.Add -> {
                val option = when (action) {
                    Action.Next -> "next"
                    Action.Add -> "add"
                    else -> "replace"
                }
                PlaybackRequest(PlaybackCommandKind.QueuePlayMedia,
                    JSONObject().put("request", arguments.put("option", option).put("shuffle", false)).toString())
            }
        }
    }

    private fun actionId(action: Action): String = "$ACTION_PREFIX${action.key}:${node.mediaId}"
}
