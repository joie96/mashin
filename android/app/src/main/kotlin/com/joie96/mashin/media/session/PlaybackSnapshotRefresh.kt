package com.joie96.mashin.media.session

import androidx.media3.common.util.UnstableApi
import org.json.JSONObject

// Confined to the player looper. The service runs each full read on its serialized core executor.
@UnstableApi
internal class PlaybackSnapshotRefresh(
    private val scheduleRead: () -> Unit,
    private val publish: (PlaybackSnapshot) -> Unit,
) {
    private var isReading = false
    private var needsAnotherRead = false
    private var pendingPlayerState: JSONObject? = null

    // Queue and user data changes during one read require exactly one follow-up read.
    fun requestRefresh() {
        if (isReading) {
            needsAnotherRead = true
            return
        }
        isReading = true
        scheduleRead()
    }

    fun onPlayerState(previous: PlaybackSnapshot, state: JSONObject) {
        if (isReading) {
            pendingPlayerState = state
            return
        }
        val updated = PlaybackSnapshotMapper.updatePlayerState(previous, state)
        if (updated == null) requestRefresh() else publish(updated)
    }

    // Fold position ticks into the completed read without reloading a long queue for every tick.
    fun onReadCompleted(snapshot: PlaybackSnapshot?) {
        val state = pendingPlayerState
        val updated = if (snapshot != null && state != null) {
            PlaybackSnapshotMapper.updatePlayerState(snapshot, state)
        } else snapshot
        val shouldRefresh = needsAnotherRead || (state != null && updated == null)
        pendingPlayerState = null
        needsAnotherRead = false
        isReading = false
        updated?.let(publish)
        if (shouldRefresh) requestRefresh()
    }
}
