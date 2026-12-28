package com.joie96.mashin.media.session

import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import com.joie96.mashin.media.artwork.MediaArtworkContentProvider
import org.json.JSONObject

@UnstableApi
internal object PlaybackSnapshotMapper {
    // Canonical Rust state is projected without native calls or a second queue owner.
    fun fromPlayerState(values: JSONObject, queue: JSONObject, userData: JSONObject? = null): PlaybackSnapshot {
        val queueItemId = values.optString("currentQueueItemId")
        val queueItems = queue.optJSONArray("items")
            ?.let { items -> (0 until items.length()).mapNotNull(items::optJSONObject) }
            ?: emptyList()
        val reportedIndex = values.optInt("currentIndex", -1).takeIf { it >= 0 }
        val selectedIndex = queueItems.indexOfFirst { it.optString("queue_item_id") == queueItemId }
            .takeIf { it >= 0 }
            ?: queue.optInt("currentIndex", -1).takeIf { it in queueItems.indices }
            ?: reportedIndex?.takeIf { it in queueItems.indices }
        val currentQueueItem = selectedIndex?.let(queueItems::get)
        val requestedMedia = values.optJSONObject("requestedMedia")
        val currentMediaItem = requestedMedia ?: currentQueueItem?.optJSONObject("media_item")
        val currentIndex = selectedIndex ?: 0
        val currentUri = currentMediaItem?.optString("uri")?.trim()?.takeIf { it.isNotEmpty() && it != "null" }
        val favoriteCategory = when (currentMediaItem?.optString("media_type")) {
            "track" -> "tracks"
            "album" -> "albums"
            "playlist" -> "playlists"
            "artist" -> "artists"
            else -> null
        }
        val favorites = favoriteCategory?.let { userData?.optJSONObject("favorites")?.optJSONArray(it) }
        val isCurrentItemFavorite = currentUri != null && favorites != null && (0 until favorites.length()).any { index ->
            favorites.optJSONObject(index)?.let { hasSameMediaIdentity(currentMediaItem, it) } == true
        }
        val durationMillis = values.optLong("durationMillis", -1L).takeIf { it > 0 }
            ?: (requestedMedia ?: currentQueueItem)?.optLong("duration")?.takeIf { it > 0 }?.times(1_000L)
        val positionMillis = values.optLong("positionMillis", 0L)
        val queueBufferedPositionMillis = currentQueueItem?.takeIf { requestedMedia == null }
            ?.optJSONObject("cache")?.optLong("cached_duration_millis", -1L)?.takeIf { it >= 0 }
        val bufferedPositionMillis = values.optLong("bufferedPositionMillis", -1L).takeIf { it >= 0 }
            ?: queueBufferedPositionMillis ?: positionMillis
        val presentationItems = if (queueItems.isEmpty() && requestedMedia != null) {
            listOf(JSONObject().put("queue_item_id", queueItemId))
        } else queueItems
        // Media3 forwards metadata extras to Auto for every row. Keep the full Rust payload local.
        val serializedMediaByQueueId = HashMap<String, String>(presentationItems.size)
        val items = presentationItems.mapIndexed { index, queueItem ->
            val currentItem = if (requestedMedia != null && index == currentIndex) {
                JSONObject().put("queue_item_id", queueItem.optString("queue_item_id"))
                    .put("name", requestedMedia.optString("name"))
                    .put("media_item", requestedMedia)
            } else queueItem
            val mediaItem = currentItem.optJSONObject("media_item")
            val id = currentItem.optString("queue_item_id")
            if (mediaItem != null) serializedMediaByQueueId[id] = mediaItem.toString()
            MediaItem.Builder()
                .setMediaId(id)
                .setMediaMetadata(
                    MediaMetadata.Builder()
                        .setTitle(mediaItem?.optString("name")?.takeIf(String::isNotBlank) ?: currentItem.optString("name"))
                        .setArtist(mediaItem?.artistNames())
                        .setAlbumTitle(mediaItem?.optJSONObject("album")?.optString("name"))
                        .setArtworkUri(MediaArtworkContentProvider.buildUri(currentItem)?.let(android.net.Uri::parse))
                        .setDurationMs(if (index == selectedIndex || (requestedMedia != null && index == currentIndex)) {
                            durationMillis
                        } else mediaItem?.optLong("duration")?.times(1_000L))
                        .build(),
                )
                .build()
        }
        return PlaybackSnapshot(
            status = playbackStatus(values),
            positionMillis = positionMillis,
            durationMillis = durationMillis,
            bufferedPositionMillis = bufferedPositionMillis.coerceAtLeast(positionMillis),
            volume = values.optInt("volume", 50).coerceIn(0, 100),
            isMuted = values.optBoolean("muted", false),
            isShuffleEnabled = queue.optBoolean("shuffleEnabled", false),
            isAutoplayEnabled = queue.optBoolean("autoplayEnabled", false),
            repeatMode = when (queue.optString("repeatMode")) {
                "one" -> Player.REPEAT_MODE_ONE
                "all" -> Player.REPEAT_MODE_ALL
                else -> Player.REPEAT_MODE_OFF
            },
            mediaItems = items,
            currentIndex = currentIndex,
            isLocalPlayback = values.optString("activeMode") == "local",
            serializedCurrentMediaItem = currentMediaItem?.takeIf { userData != null && currentUri != null && favoriteCategory != null }?.toString(),
            isCurrentItemFavorite = isCurrentItemFavorite,
            currentQueueItemId = queueItemId,
            reportedCurrentIndex = reportedIndex,
            serializedMediaByQueueId = serializedMediaByQueueId,
            serializedRequestedMedia = requestedMedia?.toString(),
            reportedDurationMillis = values.optLong("durationMillis", -1L).takeIf { it > 0 },
            queueBufferedPositionMillis = queueBufferedPositionMillis,
        )
    }

    // Transport updates retain the timeline; changed presentation metadata requires a full snapshot.
    fun updatePlayerState(previous: PlaybackSnapshot, values: JSONObject): PlaybackSnapshot? {
        val reportedDurationMillis = values.optLong("durationMillis", -1L).takeIf { it > 0 }
        if (values.optString("currentQueueItemId") != previous.currentQueueItemId ||
            values.optInt("currentIndex", -1).takeIf { it >= 0 } != previous.reportedCurrentIndex ||
            values.optJSONObject("requestedMedia")?.toString() != previous.serializedRequestedMedia ||
            reportedDurationMillis != previous.reportedDurationMillis) return null
        val positionMillis = values.optLong("positionMillis", 0L)
        val bufferedPositionMillis = values.optLong("bufferedPositionMillis", -1L).takeIf { it >= 0 }
            ?: previous.queueBufferedPositionMillis ?: positionMillis
        return previous.copy(
            status = playbackStatus(values),
            positionMillis = positionMillis,
            bufferedPositionMillis = bufferedPositionMillis.coerceAtLeast(positionMillis),
            volume = values.optInt("volume", 50).coerceIn(0, 100),
            isMuted = values.optBoolean("muted", false),
            isLocalPlayback = values.optString("activeMode") == "local",
        )
    }

    // Identity projection preserves native provider-instance boundaries.
    fun hasSameMediaIdentity(left: JSONObject, right: JSONObject): Boolean {
        val leftType = left.optString("media_type")
        val rightType = right.optString("media_type")
        if (leftType.isNotBlank() && rightType.isNotBlank() && leftType != rightType) return false
        val leftUri = left.optString("uri").trim()
        val rightUri = right.optString("uri").trim()
        if (leftUri.isNotEmpty() && leftUri != "null" && leftUri.equals(rightUri, ignoreCase = true)) return true
        val leftProvider = left.optString("provider")
        val rightProvider = right.optString("provider")
        val leftId = left.optString("item_id")
        val rightId = right.optString("item_id")
        if (leftProvider.isNotBlank() && leftId.isNotBlank() && leftProvider == rightProvider && leftId == rightId) return true
        val leftMappings = left.providerMappings()
        val rightMappings = right.providerMappings()
        return leftMappings.any { mapping ->
            val instance = mapping.optString("provider_instance")
            val itemId = mapping.optString("item_id")
            instance.isNotBlank() && itemId.isNotBlank() && (
                (instance == rightProvider && itemId == rightId) || rightMappings.any { other ->
                    instance == other.optString("provider_instance") && itemId == other.optString("item_id")
                })
        } || rightMappings.any { mapping ->
            leftProvider.isNotBlank() && leftId.isNotBlank() &&
                mapping.optString("provider_instance") == leftProvider && mapping.optString("item_id") == leftId
        }
    }

    // Boundary metadata mapping.
    private fun playbackStatus(values: JSONObject): PlaybackStatus = when (values.optString("playbackState", "idle")) {
        "playing" -> PlaybackStatus.Playing
        "paused" -> PlaybackStatus.Paused
        "buffering" -> PlaybackStatus.Buffering
        "seeking" -> PlaybackStatus.Seeking
        "uninitialized" -> PlaybackStatus.Uninitialized
        "error" -> PlaybackStatus.Error
        else -> PlaybackStatus.Idle
    }

    private fun JSONObject.providerMappings(): List<JSONObject> = optJSONArray("provider_mappings")
        ?.let { mappings -> (0 until mappings.length()).mapNotNull(mappings::optJSONObject) }
        ?: emptyList()

    private fun JSONObject.artistNames(): String? = optJSONArray("artists")
        ?.let { artists -> (0 until artists.length()).mapNotNull(artists::optJSONObject) }
        ?.map { artist -> artist.optString("name") }
        ?.filter(String::isNotBlank)
        ?.joinToString(", ")
        ?.takeIf(String::isNotBlank)

}
