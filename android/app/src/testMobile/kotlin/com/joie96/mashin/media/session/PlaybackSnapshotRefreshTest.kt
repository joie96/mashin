package com.joie96.mashin.media.session

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class PlaybackSnapshotRefreshTest {
    private var reads = 0
    private val published = mutableListOf<PlaybackSnapshot>()
    private val refresh = PlaybackSnapshotRefresh({ reads++ }, { published.add(it) })

    // Simulate events arriving between the native read and its main-thread completion.
    @Test
    fun changesDuringAReadTriggerOneFollowUpEvenWhenTheCurrentTrackStaysTheSame() {
        val first = PlaybackSnapshotMapper.fromPlayerState(JSONObject("""{"currentQueueItemId":"a"}"""),
            JSONObject("""{"items":[{"queue_item_id":"a"}]}"""))
        val latest = PlaybackSnapshotMapper.fromPlayerState(JSONObject("""{"currentQueueItemId":"a"}"""),
            JSONObject("""{"items":[{"queue_item_id":"a"},{"queue_item_id":"b"}]}"""))
        refresh.requestRefresh()
        repeat(5) { refresh.requestRefresh() }
        assertEquals(1, reads)
        refresh.onReadCompleted(first)
        assertEquals(2, reads)
        refresh.onReadCompleted(latest)
        assertEquals(2, reads)
        assertEquals(listOf("a", "b"), published.last().mediaItems.map { it.mediaId })
    }

    @Test
    fun latestPositionMergesWithoutReadingTheQueueAgain() {
        val snapshot = PlaybackSnapshot.empty()
        refresh.requestRefresh()
        for (position in 1..10) refresh.onPlayerState(snapshot, JSONObject().put("positionMillis", position))
        refresh.onReadCompleted(snapshot)
        assertEquals(1, reads)
        assertEquals(10L, published.single().positionMillis)
        assertSame(snapshot.mediaItems, published.single().mediaItems)
    }

    @Test
    fun trackChangeAndFailedReadsKeepPendingUpdates() {
        val first = PlaybackSnapshot.empty()
        refresh.requestRefresh()
        refresh.onPlayerState(first, JSONObject().put("currentQueueItemId", "new"))
        refresh.onReadCompleted(first)
        assertTrue(published.isEmpty())
        assertEquals(2, reads)
        refresh.requestRefresh()
        refresh.onReadCompleted(null)
        assertEquals(3, reads)
        val latest = first.copy(currentQueueItemId = "new")
        refresh.onReadCompleted(latest)
        assertSame(latest, published.single())
    }
}
