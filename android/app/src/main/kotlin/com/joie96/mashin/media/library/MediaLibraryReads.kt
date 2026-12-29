package com.joie96.mashin.media.library

import com.google.common.util.concurrent.FutureCallback
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import com.google.common.util.concurrent.MoreExecutors
import com.google.common.util.concurrent.SettableFuture
import org.json.JSONArray
import org.json.JSONObject

internal enum class LibraryReadKind(val command: String, val catalog: String, val value: String, val mediaType: String) {
    Recent("recentlyPlayedTracks", "RecentlyPlayed", "Tracks", "track"),
    AlbumTracks("albumTracks", "AlbumTracks", "Tracks", "track"),
    PlaylistTracks("playlistTracks", "PlaylistTracks", "Tracks", "track"),
    Artist("artist", "Artist", "Artist", "artist"),
    ArtistAlbums("artistAlbums", "ArtistAlbums", "Albums", "album"),
    ArtistTopTracks("artistTopTracks", "ArtistTopTracks", "Tracks", "track"),
    SimilarArtists("similarArtists", "SimilarArtists", "Artists", "artist"),
    HomeRecommendations("recommendations", "", "", "home"),
    ExploreRecommendations("recommendations", "", "", "explore"),
}

internal data class LibraryRead(val kind: LibraryReadKind, val itemId: String? = null, val provider: String? = null)

/** Request-local observations only; the Rust catalog remains the sole persistent library owner. */
internal class MediaLibraryReads(private val query: (String, String?) -> ListenableFuture<String>) {
    private class Observation {
        val firstValue = SettableFuture.create<String>()
        var currentValue: String? = null
        var request: ListenableFuture<String>? = null
        var error: Throwable? = null
        var hasConfirmedRecommendationFolders = false
        var isCatalogComplete = false
        var hasRetainedEmptyResult = false
        var recommendation: JSONObject? = null
        var recommendationSequence = 0L
        var requiresRefresh = false
    }
    private val observations = mutableMapOf<LibraryRead, Observation>()
    private var isClosed = false
    var onChanged: ((LibraryRead) -> Unit)? = null
    var onInvalidated: ((LibraryRead) -> Unit)? = null

    // Lifecycle and last-consumer release.
    @Synchronized
    fun close() {
        isClosed = true
        invalidate()
        onChanged = null
        onInvalidated = null
    }

    @Synchronized
    fun invalidate() {
        observations.keys.toList().forEach(::release)
    }

    @Synchronized
    fun release(read: LibraryRead) {
        val observation = observations.remove(read) ?: return
        observation.firstValue.cancel(false)
        observation.request?.cancel(false)
    }

    // Explicit retries and change signals never restart a failed read from its own callback.
    @Synchronized
    fun retryFailed(read: LibraryRead) {
        if (observations[read]?.error != null) restart(read)
    }

    @Synchronized
    fun refreshRecommendations() {
        observations.toMap().forEach { (read, observation) ->
            if (read.kind.command == "recommendations") {
                if (observation.request?.isDone == true) restart(read)
                else observation.requiresRefresh = true
            }
        }
    }

    // Current values are independent of the still-running native refresh.
    @Synchronized
    fun results(read: LibraryRead): ListenableFuture<String> {
        check(!isClosed) { "Library reads are closed" }
        val observation = observations[read] ?: start(read, Observation())
        return observation.currentValue?.let(Futures::immediateFuture) ?: observation.firstValue
    }

    @Synchronized
    fun failure(read: LibraryRead): Throwable? = observations[read]?.error

    @Synchronized
    fun shouldWaitForEmptyResult(read: LibraryRead): Boolean = observations[read]?.let {
        !it.isCatalogComplete && !it.hasRetainedEmptyResult
    } ?: true

    @Synchronized
    fun hasConfirmedRecommendationFolders(read: LibraryRead): Boolean =
        observations[read]?.hasConfirmedRecommendationFolders == true

    // Native tagged catalog envelopes are decoded only at this boundary.
    @Synchronized
    fun onCoreEvent(event: JSONObject) {
        if (event.optString("type") == "recommendations_updated") {
            observations.toMap().forEach { (read, observation) ->
                if (read.kind.command == "recommendations" && read.kind.mediaType == event.optString("view")) {
                    event.optJSONObject("snapshot")?.let { acceptRecommendation(read, observation, it) }
                }
            }
            return
        }
        val query = when (val identity = event.opt("query")) {
            is JSONObject -> identity
            is String -> JSONObject().put(identity, JSONObject())
            else -> return
        }
        val status = event.optJSONObject("snapshot")
        if (query.has("RecommendationFolders") && status?.optString("knowledge") == "observed_response" &&
            (status.optString("phase") == "ready" || status.optBoolean("is_server_complete"))) {
            observations.toMap().forEach { (read, observation) ->
                if (read.kind.command == "recommendations" && !observation.hasConfirmedRecommendationFolders) {
                    observation.hasConfirmedRecommendationFolders = true
                    onChanged?.invoke(read)
                }
            }
        }
        observations.toMap().forEach { (read, observation) ->
            if (read.kind.command == "recommendations") {
                if (event.optString("type") == "catalog_read_changed" &&
                    event.optJSONObject("snapshot")?.optString("phase") == "invalidated" &&
                    observesRecommendationQuery(observation.currentValue, query)) {
                    release(read)
                    onInvalidated?.invoke(read)
                }
                return@forEach
            }
            val identity = query.optJSONObject(read.kind.catalog) ?: return@forEach
            if (read.kind == LibraryReadKind.Recent) {
                if (identity.optInt("limit", -1) != 50) return@forEach
            } else if (identity.optString("item_id") != read.itemId || identity.optString("provider") != read.provider) return@forEach
            if (read.kind == LibraryReadKind.SimilarArtists && identity.optInt("limit", -1) != 50) return@forEach
            if (read.kind == LibraryReadKind.PlaylistTracks && identity.optBoolean("allow_dynamic_tracks")) return@forEach
            if (event.optString("type") == "catalog_read_changed") {
                when (status?.optString("phase")) {
                    "ready", "failed" -> completeCatalog(read, observation)
                    "refreshing" -> if (status.optBoolean("is_server_complete")) completeCatalog(read, observation)
                    "invalidated" -> {
                        release(read)
                        onInvalidated?.invoke(read)
                    }
                }
            } else if (event.optString("type") == "catalog_updated") {
                val value = event.optJSONObject("value") ?: return@forEach
                val result = if (read.kind == LibraryReadKind.Artist) value.optJSONObject(read.kind.value)
                    else value.optJSONArray(read.kind.value)
                result?.let { accept(read, observation, it.toString()) }
            }
        }
    }

    // Replacement retains visible data but revokes callbacks from the previous request.
    private fun restart(read: LibraryRead) {
        val previous = observations.remove(read) ?: return
        previous.request?.cancel(false)
        previous.firstValue.cancel(false)
        start(read, Observation().apply {
            currentValue = previous.currentValue
            hasRetainedEmptyResult = previous.isCatalogComplete && previous.currentValue == "[]"
            recommendation = previous.recommendation
            recommendationSequence = previous.recommendationSequence
        })
    }

    private fun start(read: LibraryRead, created: Observation): Observation {
        observations[read] = created
        val argument = JSONObject().apply {
            if (read.kind.command == "recommendations") put("view", read.kind.mediaType)
            if (read.kind == LibraryReadKind.Recent || read.kind == LibraryReadKind.SimilarArtists) put("limit", 50)
            read.itemId?.let { put("itemId", it) }
            read.provider?.let { put("provider", it) }
        }
        try {
            val request = query(read.kind.command, argument.toString())
            created.request = request
            Futures.addCallback(request, object : FutureCallback<String> {
                override fun onSuccess(value: String?) {
                    try {
                        if (read.kind.command == "recommendations") {
                            acceptRecommendation(read, created, JSONObject(checkNotNull(value)))
                        } else if (read.kind == LibraryReadKind.Artist) {
                            accept(read, created, JSONObject(checkNotNull(value)).toString())
                        } else {
                            accept(read, created, JSONArray(checkNotNull(value)).toString())
                            completeCatalog(read, created)
                        }
                    } catch (error: Exception) { fail(read, created, error) }
                }
                override fun onFailure(error: Throwable) = fail(read, created, error)
            }, MoreExecutors.directExecutor())
        } catch (error: Exception) { fail(read, created, error) }
        created.request?.addListener({ synchronized(this) {
            if (!isClosed && observations[read] === created && created.requiresRefresh) restart(read)
        } }, MoreExecutors.directExecutor())
        return created
    }

    // Owner identity rejects terminal results from canceled or replaced requests.
    @Synchronized
    private fun completeCatalog(read: LibraryRead, observation: Observation) {
        if (isClosed || observations[read] !== observation || observation.isCatalogComplete) return
        observation.isCatalogComplete = true
        if (observation.currentValue == "[]") onChanged?.invoke(read)
    }

    private fun observesRecommendationQuery(value: String?, query: JSONObject): Boolean {
        if (query.has("RecommendationFolders")) return true
        val folderQuery = query.optJSONObject("RecommendationItems")
        val playlistQuery = query.optJSONObject("PlaylistTracks")
        if (folderQuery == null && playlistQuery == null) return false
        val folders = value?.let(::JSONObject)?.optJSONArray("folders") ?: return false
        for (index in 0 until folders.length()) {
            val folder = folders.getJSONObject(index)
            if (folderQuery != null && sameReference(folder, folderQuery)) return true
            val items = folder.optJSONArray("items") ?: continue
            if (playlistQuery != null) for (itemIndex in 0 until items.length()) {
                val item = items.getJSONObject(itemIndex)
                if (item.optString("media_type") == "playlist" && sameReference(item, playlistQuery)) return true
            }
        }
        return false
    }

    private fun sameReference(item: JSONObject, query: JSONObject): Boolean =
        item.optString("item_id") == query.optString("item_id") && item.optString("provider") == query.optString("provider")

    @Synchronized
    private fun acceptRecommendation(read: LibraryRead, observation: Observation, snapshot: JSONObject) {
        if (isClosed || observations[read] !== observation) return
        val previous = observation.recommendation
        val revision = snapshot.optLong("revision")
        val previousRevision = previous?.optLong("revision") ?: 0L
        if (revision != 0L && revision < previousRevision) return
        val delta = snapshot.optJSONObject("delta")
        val projected = if (delta != null) {
            val sequence = delta.getLong("sequence")
            if (revision == previousRevision && sequence <= observation.recommendationSequence) return
            val isNewRead = revision > previousRevision
            val expected = if (isNewRead) 1L else observation.recommendationSequence + 1L
            if (delta.getLong("revision") != revision || sequence != expected) {
                release(read)
                onInvalidated?.invoke(read)
                return
            }
            val folders = mutableMapOf<Pair<String, String>, JSONObject>()
            fun addFolders(values: JSONArray?) {
                if (values == null) return
                for (index in 0 until values.length()) {
                    val folder = values.getJSONObject(index)
                    folders[folder.getString("provider") to folder.getString("item_id")] = folder
                }
            }
            if (!isNewRead) addFolders(previous?.optJSONArray("folders"))
            addFolders(snapshot.getJSONArray("folders"))
            val order = delta.getJSONArray("order")
            val ordered = JSONArray()
            val seen = mutableSetOf<Pair<String, String>>()
            for (index in 0 until order.length()) {
                val identity = order.getJSONObject(index)
                val key = identity.getString("provider") to identity.getString("item_id")
                val folder = folders[key]
                if (folder == null || !seen.add(key)) {
                    release(read)
                    onInvalidated?.invoke(read)
                    return
                }
                ordered.put(folder)
            }
            observation.recommendationSequence = sequence
            JSONObject().put("revision", revision).put("folders", ordered)
                .put("is_loading", snapshot.getBoolean("is_loading"))
                .put("has_load_error", snapshot.getBoolean("has_load_error"))
        } else {
            if (revision != 0L && revision == previousRevision && observation.recommendationSequence > 0) return
            observation.recommendationSequence = 0
            snapshot
        }
        observation.recommendation = projected
        accept(read, observation, projected.toString())
    }

    @Synchronized
    private fun accept(read: LibraryRead, observation: Observation, value: String) {
        if (isClosed || observations[read] !== observation || observation.currentValue == value) return
        observation.currentValue = value
        observation.error = null
        observation.firstValue.set(value)
        onChanged?.invoke(read)
    }

    @Synchronized
    private fun fail(read: LibraryRead, observation: Observation, error: Throwable) {
        if (!isClosed && observations[read] === observation) {
            observation.isCatalogComplete = true
            observation.error = error
            if (observation.currentValue == null) observation.firstValue.setException(error)
            onChanged?.invoke(read)
        }
    }
}
