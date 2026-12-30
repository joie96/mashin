package com.joie96.mashin.media.session

import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi

internal enum class PlaybackStatus {
    Idle, Uninitialized, Playing, Paused, Buffering, Seeking, Error,
}

@UnstableApi
internal data class PlaybackSnapshot(
    val status: PlaybackStatus,
    val positionMillis: Long,
    val durationMillis: Long?,
    val bufferedPositionMillis: Long,
    val volume: Int,
    val isMuted: Boolean,
    val isShuffleEnabled: Boolean,
    val repeatMode: Int,
    val mediaItems: List<MediaItem>,
    val currentIndex: Int,
    val isAutoplayEnabled: Boolean = false,
    val isLocalPlayback: Boolean = true,
    val serializedCurrentMediaItem: String? = null,
    val isCurrentItemFavorite: Boolean = false,
    val currentQueueItemId: String = "",
    val reportedCurrentIndex: Int? = null,
    val serializedMediaByQueueId: Map<String, String> = emptyMap(),
    val serializedRequestedMedia: String? = null,
    val reportedDurationMillis: Long? = null,
    val queueBufferedPositionMillis: Long? = null,
) {
    val hasPlaybackIntent: Boolean
        get() = status == PlaybackStatus.Playing || status == PlaybackStatus.Buffering || status == PlaybackStatus.Seeking

    // Media3 maps IDLE to STATE_NONE, which hides Auto's player even for a restored queue item.
    val playerState: Int
        get() = when {
            mediaItems.isEmpty() -> Player.STATE_IDLE
            status == PlaybackStatus.Buffering || status == PlaybackStatus.Seeking -> Player.STATE_BUFFERING
            status == PlaybackStatus.Playing || status == PlaybackStatus.Paused -> Player.STATE_READY
            status == PlaybackStatus.Idle && isLocalPlayback && hasCurrentQueueItem -> Player.STATE_READY
            else -> Player.STATE_IDLE
        }

    private val hasCurrentQueueItem: Boolean
        get() = currentQueueItemId.isNotBlank() && currentQueueItemId == mediaItems.getOrNull(currentIndex)?.mediaId

    companion object {
        // An empty projection does not invent a Media3 timeline.
        fun empty() = PlaybackSnapshot(PlaybackStatus.Idle, 0, null, 0, 50, false, false, Player.REPEAT_MODE_OFF, emptyList(), 0)
    }
}
