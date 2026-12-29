package com.joie96.mashin.media.library

import android.content.ContentResolver
import android.content.Context
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.LibraryResult
import androidx.media3.session.MediaConstants
import androidx.media3.session.MediaLibraryService
import androidx.media3.session.MediaSession
import androidx.media3.session.SessionResult
import com.joie96.mashin.core.RustCoreBridge
import com.joie96.mashin.core.NativeQueryRequests
import com.joie96.mashin.media.artwork.MediaArtworkContentProvider
import com.joie96.mashin.media.session.PlaybackCommandKind
import com.joie96.mashin.media.session.PlaybackRequest
import com.joie96.mashin.R
import com.google.common.collect.ImmutableList
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import com.google.common.util.concurrent.MoreExecutors
import com.google.common.util.concurrent.SettableFuture
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import org.json.JSONArray
import org.json.JSONObject

// Online media-library browsing and Media3 playback identity mapping.
@UnstableApi
internal class MediaLibraryBrowser(
    private val context: Context,
    search: MediaLibrarySearch? = null,
    private val query: (String, String?) -> String? = { kind, argument -> RustCoreBridge.query(kind, argument) },
    private val queryRequests: NativeQueryRequests = NativeQueryRequests(),
    private val catalogQuery: (String, String?) -> ListenableFuture<String> = queryRequests::execute,
    private val notifyContentChanged: (MediaLibraryService.MediaLibrarySession, String, Int) -> Unit =
        { session, parent, count -> session.notifyChildrenChanged(parent, count, null) },
    private val dispatchCommand: (PlaybackRequest) -> ListenableFuture<*>,
) : MediaLibraryService.MediaLibrarySession.Callback {
    private val search = search ?: MediaLibrarySearch(catalogQuery)
    private val catalogReads = MediaLibraryReads(catalogQuery)
    private val parentReads = ConcurrentHashMap<String, LibraryRead>()
    private val parentOwnership = Any()
    private val parentConsumers = ConcurrentHashMap<MediaSession.ControllerInfo, MutableSet<String>>()
    private val subscriptions = ConcurrentHashMap<MediaSession.ControllerInfo, MutableSet<String>>()
    private val controllerSearches = ConcurrentHashMap<MediaSession.ControllerInfo, String>()
    private val activeRequests = ConcurrentHashMap<ListenableFuture<*>, Pair<MediaSession.ControllerInfo, String>>()
    private val deliveredValues = ConcurrentHashMap<String, List<String>>()
    private val pendingChanges = ConcurrentHashMap<String, Int>()
    private val readRevision = AtomicLong()
    private val browseExecutor = MoreExecutors.listeningDecorator(Executors.newSingleThreadExecutor())
    private val mainHandler = Handler(Looper.getMainLooper())
    private var isClosed = false
    private val libraryItemsById = ConcurrentHashMap<String, MediaItem>()
    private val serializedMediaItems = ConcurrentHashMap<String, String>()
    private val serializedTrackLists = ConcurrentHashMap<String, String>()
    private val trackStarts = ConcurrentHashMap<String, TrackStart>()
    private val trackMenus = mutableMapOf<MediaSession.ControllerInfo, TrackContextMenu>()
    val trackMenuButton = TrackContextMenu.button(MediaArtworkContentProvider.trackMenuIcon)
    private val fallbackMenus = ConcurrentHashMap<MediaSession.ControllerInfo, Map<String, TrackContextMenu>>()
    private val autoTrackSelections = ConcurrentHashMap<MediaSession.ControllerInfo, Map<String, TrackSelection>>()
    private val mediaProjections = ConcurrentHashMap<String, MediaProjection>()
    private val catalogSnapshots = ConcurrentHashMap<LibraryRead, Pair<String, JSONObject>>()
    @Volatile private var userDataProjection: Pair<String, JSONObject>? = null
    private val identifierSequence = AtomicLong()
    private val deliveredParents = ConcurrentHashMap<String, List<String>>()
    private val browserSessions = mutableMapOf<MediaSession.ControllerInfo, MediaLibraryService.MediaLibrarySession>()
    private data class LibraryChildren(val items: List<MediaItem>, val isLoading: Boolean = false)
    private data class TrackSelection(val item: MediaItem, val start: TrackStart)
    private class TrackStart(private val tracks: List<JSONObject>, private val index: Int) {
        fun serializedTrack(): String = tracks[index].toString()

        fun request() = PlaybackRequest(
            PlaybackCommandKind.QueuePlayMedia,
            JSONObject().put("request", JSONObject()
                .put("mediaItems", JSONArray(tracks.drop(index)))
                .put("option", "replace")
                .put("shuffle", false)).toString(),
        )
    }
    private inner class MediaProjection(
        val source: String,
        val includeTrackListActions: Boolean,
        val fallbackIconResource: Int?,
        val mediaType: String?,
    ) : AbstractList<MediaItem>() {
        private val records = JSONArray(source).let { items ->
            (0 until items.length()).mapNotNull(items::optJSONObject).onEach { item ->
                if (mediaType != null && !item.has("media_type")) item.put("media_type", mediaType)
            }.filter { it.optString("item_id").ifEmpty { it.optString("uri") }.isNotEmpty() }
        }
        private val actions = if (includeTrackListActions) {
            JSONArray().apply { records.filter { it.optString("media_type") == "track" }.forEach(::put) }
                .takeIf { it.length() > 0 }?.let(::createTrackListActions) ?: emptyList()
        } else emptyList()
        private val tracks = records.filter { it.optString("media_type") == "track" }
        private val projectionId = identifierSequence.incrementAndGet()
        private val trackIndices = buildMap {
            var trackIndex = 0
            records.forEachIndexed { index, item ->
                if (item.optString("media_type") == "track") put(index, trackIndex++)
            }
        }
        val mediaIds = actions.map { it.mediaId } + records.mapIndexed { index, item ->
            if (index in trackIndices) "browse:track:container:$projectionId:$index"
            else "browse:${item.optString("media_type")}:${item.optString("provider")}:${item.optString("item_id").ifEmpty { item.optString("uri") }}"
        }
        val content = records.map { it.toString() }
        private val materialized = ConcurrentHashMap<Int, MediaItem>()
        override val size: Int get() = actions.size + records.size

        override fun get(index: Int): MediaItem {
            if (index !in indices) throw IndexOutOfBoundsException(index.toString())
            if (index < actions.size) return libraryItemsById[actions[index].mediaId] ?: actions[index]
            return materialized.computeIfAbsent(index) {
                val recordIndex = index - actions.size
                val mediaId = mediaIds[index]
                serializedMediaItems[mediaId] = content[recordIndex]
                trackIndices[recordIndex]?.let { trackStarts[mediaId] = TrackStart(tracks, it) }
                materializeMediaItem(records[recordIndex], mediaId, fallbackIconResource)
            }
        }

        fun invalidateArtwork(changed: Set<String>) {
            materialized.entries.removeIf { it.value.mediaId in changed }
        }

        fun releasePlaybackEntries() {
            actions.forEach { action ->
                serializedTrackLists.remove(action.mediaId)
                libraryItemsById.remove(action.mediaId)
            }
            trackIndices.keys.forEach { index ->
                val mediaId = mediaIds[actions.size + index]
                trackStarts.remove(mediaId)
                serializedMediaItems.remove(mediaId)
                libraryItemsById.remove(mediaId)
            }
        }
    }
    private data class PendingBrowse(
        val parentId: String,
        val page: Int,
        val pageSize: Int,
        val params: MediaLibraryService.LibraryParams?,
        val result: SettableFuture<LibraryResult<ImmutableList<MediaItem>>>,
    )
    private val pendingBrowses = ConcurrentHashMap.newKeySet<PendingBrowse>()

    init {
        catalogReads.onChanged = { read -> updateParents(parentReads.filterValues { it == read }.keys) }
        catalogReads.onInvalidated = { read ->
            val revision = readRevision.get()
            mainHandler.post { if (!isClosed && revision == readRevision.get()) {
                parentReads.filterValues { it == read }.keys.forEach { parent ->
                    activeRequests.filterValues { it.second == parent }.keys.toList().forEach { it.cancel(false) }
                    deliveredValues.remove(parent)
                    notifyBrowserSessions(parent, 0)
                }
            } }
        }
        this.search.onResultsChanged = { query, category, result, itemCount ->
            mainHandler.post {
                if (!isClosed && this.search.isCurrent(query, category, result)) {
                    notifyBrowserSessions("search:${category.resultKey}?$query",
                        itemCount + if (category == SearchMediaCategory.Tracks && itemCount > 0) 2 else 0)
                }
            }
        }
        this.search.onSearchInvalidated = { query ->
            mainHandler.post {
                if (!isClosed) SearchMediaCategory.entries.forEach { category ->
                    notifyBrowserSessions("search:${category.resultKey}?$query", 0)
                }
            }
        }
    }

    // Browser and controller lifecycle.
    fun close() {
        isClosed = true
        readRevision.incrementAndGet()
        pendingBrowses.forEach { it.result.cancel(false) }
        pendingBrowses.clear()
        trackMenus.clear()
        fallbackMenus.clear()
        autoTrackSelections.clear()
        deliveredParents.clear()
        pendingChanges.clear()
        deliveredValues.clear()
        mediaProjections.values.forEach { it.releasePlaybackEntries() }
        mediaProjections.clear()
        catalogSnapshots.clear()
        userDataProjection = null
        parentConsumers.clear()
        subscriptions.clear()
        controllerSearches.clear()
        activeRequests.keys.toList().forEach { it.cancel(false) }
        parentReads.clear()
        browserSessions.clear()
        search.close()
        catalogReads.close()
        queryRequests.close()
        browseExecutor.shutdown()
    }

    // The legacy browser binder has no per-client disconnect callback when its last client leaves.
    fun onLegacyBrowserUnbound(session: MediaSession) {
        browserSessions.filterValues { it === session }.keys.forEach { onDisconnected(session, it) }
    }

    override fun onDisconnected(session: MediaSession, controller: MediaSession.ControllerInfo) {
        browserSessions.remove(controller)
        trackMenus.remove(controller)
        fallbackMenus.remove(controller)
        autoTrackSelections.remove(controller)
        subscriptions.remove(controller)
        parentConsumers[controller]?.toList()?.forEach { releaseParent(controller, it) }
        controllerSearches.remove(controller)?.let(::releaseSearchIfUnused)
        activeRequests.filterValues { it.first == controller }.keys.toList().forEach { it.cancel(false) }
    }

    override fun onSubscribe(session: MediaLibraryService.MediaLibrarySession, browser: MediaSession.ControllerInfo,
        parentId: String, params: MediaLibraryService.LibraryParams?): ListenableFuture<LibraryResult<Void>> {
        if (isClosed) return Futures.immediateFuture(LibraryResult.ofError(LibraryResult.RESULT_ERROR_UNKNOWN))
        browserSessions[browser] = session
        subscriptions.computeIfAbsent(browser) { ConcurrentHashMap.newKeySet() }.add(parentId)
        retainParent(browser, parentId)
        return Futures.immediateFuture(LibraryResult.ofVoid(params))
    }

    override fun onUnsubscribe(session: MediaLibraryService.MediaLibrarySession, browser: MediaSession.ControllerInfo,
        parentId: String): ListenableFuture<LibraryResult<Void>> {
        subscriptions[browser]?.remove(parentId)
        releaseParent(browser, parentId)
        activeRequests.filterValues { it.first == browser && it.second == parentId }.keys.toList().forEach { it.cancel(false) }
        return Futures.immediateFuture(LibraryResult.ofVoid(null))
    }

    // Rust events retry only requests that are still waiting for their snapshot data.
    fun onUserDataAvailable() {
        updateParents((pendingBrowses.map { it.parentId } + deliveredParents.keys)
            .filter { it == "node:playlists" || it.startsWith("favorites:") }.toSet())
    }

    fun onCoreEvent(eventType: String, proxyId: String? = null, artworkRevision: Long? = null, catalogEvent: JSONObject? = null) {
        if (isClosed) return
        if (catalogEvent != null) queryRequests.onCoreEvent(catalogEvent)
        if (catalogEvent != null) search.onCatalogEvent(catalogEvent)
        if (catalogEvent != null) catalogReads.onCoreEvent(catalogEvent)
        if (eventType == "recommendations_changed") catalogReads.refreshRecommendations()
        if ((eventType == "cache_cleared" && artworkRevision == null) || eventType == "session_changed") {
            readRevision.incrementAndGet()
            activeRequests.keys.toList().forEach { it.cancel(false) }
            search.invalidate()
            catalogReads.invalidate()
            queryRequests.invalidate()
            parentReads.clear()
            pendingChanges.clear()
            deliveredValues.clear()
            mediaProjections.clear()
            catalogSnapshots.clear()
            userDataProjection = null
            serializedMediaItems.clear()
            serializedTrackLists.clear()
            trackStarts.clear()
            trackMenus.clear()
            fallbackMenus.clear()
            autoTrackSelections.clear()
            libraryItemsById.clear()
            deliveredParents.keys.forEach { parent ->
                notifyBrowserSessions(parent, 0)
            }
            if (eventType == "session_changed") {
                controllerSearches.clear()
                deliveredParents.clear()
            }
        }
        if (artworkRevision != null) {
            val changed = mutableSetOf<String>()
            libraryItemsById.replaceAll { id, item ->
                val uri = MediaArtworkContentProvider.reviseUri(item.mediaMetadata.artworkUri, proxyId, artworkRevision)
                if (uri == null) item else {
                    changed.add(id)
                    item.buildUpon().setMediaMetadata(item.mediaMetadata.buildUpon().setArtworkUri(uri).build()).build()
                }
            }
            mediaProjections.values.forEach { it.invalidateArtwork(changed) }
            deliveredParents.forEach { (parent, children) ->
                if (children.any(changed::contains)) notifyBrowserSessions(parent, children.size)
            }
        }
        if (eventType !in setOf("recommendations_changed", "user_data_changed", "user_data_favorites_changed", "user_data_metadata_changed")) return
        if (eventType == "user_data_favorites_changed" || eventType == "user_data_changed") {
            trackMenus.forEach { (controller, menu) ->
                if (subscriptions[controller]?.contains(menu.node.mediaId) == true) {
                    browserSessions[controller]?.let { notifyContentChanged(it, menu.node.mediaId, menu.itemCount) }
                }
            }
        }
        updateParents((pendingBrowses.map { it.parentId } + deliveredParents.keys).filter { parent ->
            if (eventType == "user_data_favorites_changed") parent.startsWith("favorites:")
            else if (eventType == "user_data_changed" || eventType == "user_data_metadata_changed") parent.startsWith("favorites:") || parent == "node:playlists" || parent.startsWith("browse:playlist:")
            else parent.startsWith("home:") || parent.startsWith("discover:")
        }.toSet())
    }

    // Controller media selection and canonical playback requests.
    fun openTrackMenu(controller: MediaSession.ControllerInfo, args: Bundle): SessionResult {
        val mediaId = args.getString(MediaConstants.EXTRA_KEY_MEDIA_ID)
            ?: return SessionResult(SessionResult.RESULT_ERROR_BAD_VALUE)
        if (isClosed) return SessionResult(SessionResult.RESULT_ERROR_BAD_VALUE)
        val retained = autoTrackSelections[controller]?.get(mediaId)
        val start = trackStarts[mediaId] ?: retained?.start ?: return SessionResult(SessionResult.RESULT_ERROR_BAD_VALUE)
        val track = libraryItemsById[mediaId] ?: retained?.item ?: return SessionResult(SessionResult.RESULT_ERROR_BAD_VALUE)
        val menu = TrackContextMenu(identifierSequence.incrementAndGet().toString(), track, start.serializedTrack(), ::resourceUri)
        trackMenus[controller] = menu
        return menu.navigationResult()
    }

    override fun onSetMediaItems(
        mediaSession: MediaSession,
        controller: MediaSession.ControllerInfo,
        mediaItems: List<MediaItem>,
        startIndex: Int,
        startPositionMs: Long,
    ): ListenableFuture<MediaSession.MediaItemsWithStartPosition> {
        if (mediaItems.any { TrackContextMenu.isAction(it.mediaId) } &&
            (!controller.isTrusted || mediaItems.size != 1)) {
            return Futures.immediateFailedFuture(SecurityException("Invalid track menu selection"))
        }
        val resolvedItems = mediaItems.map { item ->
            val mediaId = item.mediaId
            (libraryItemsById[mediaId] ?: resolveAutoPlaybackItem(controller, mediaId) ?: item).buildUpon()
                .setUri(android.net.Uri.Builder().scheme("mashin").authority("media").appendPath(item.mediaId).build())
                .build()
        }
        return Futures.immediateFuture(MediaSession.MediaItemsWithStartPosition(resolvedItems, startIndex, startPositionMs))
    }

    fun startPlayback(mediaId: String): ListenableFuture<*> {
        if (TrackContextMenu.isAction(mediaId)) {
            val request = trackMenus.values.firstNotNullOfOrNull { it.request(mediaId) }
                ?: return Futures.immediateFailedFuture<Any>(IllegalArgumentException("Unknown track menu action"))
            return dispatchCommand(request)
        }
        if (mediaId.startsWith("artistRadio:")) {
            val artist = serializedMediaItems[mediaId.removePrefix("artistRadio:")]
                ?: return Futures.immediateFailedFuture<Any>(IllegalArgumentException("unknown Android media ID: $mediaId"))
            return dispatchCommand(PlaybackRequest(PlaybackCommandKind.StartRadio,
                JSONObject().put("mediaItems", JSONArray().put(JSONObject(artist))).toString()))
        }
        serializedTrackLists[mediaId]?.let { serializedItems ->
            return dispatchCommand(PlaybackRequest(
                PlaybackCommandKind.QueuePlayMedia,
                JSONObject().put("request", JSONObject()
                    .put("mediaItems", JSONArray(serializedItems))
                    .put("option", "replace")
                    .put("shuffle", mediaId.startsWith("action:shuffle:")))
                    .toString(),
            ))
        }
        val trackStart = trackStarts[mediaId]
            ?: autoTrackSelections.values.firstNotNullOfOrNull { it[mediaId]?.start }
        if (trackStart != null) return dispatchCommand(trackStart.request())
        serializedMediaItems[mediaId]?.let { serializedItem ->
            return dispatchCommand(PlaybackRequest(
                PlaybackCommandKind.QueuePlayMedia,
                JSONObject().put("request", JSONObject().put("mediaItems", JSONArray().put(JSONObject(serializedItem)))
                    .put("option", "replace")).toString(),
            ))
        }
        return Futures.immediateFailedFuture<Any>(IllegalArgumentException("unknown Android media ID: $mediaId"))
    }

    // Library queries and search results.
    override fun onGetLibraryRoot(
        session: MediaLibraryService.MediaLibrarySession,
        browser: MediaSession.ControllerInfo,
        params: MediaLibraryService.LibraryParams?,
    ): ListenableFuture<LibraryResult<MediaItem>> {
        return Futures.immediateFuture(LibraryResult.ofItem(libraryItem("root", "Mashin", false), params))
    }

    // Keep the source list playable for other controllers. Only Auto's fallback rows open menus.
    fun autoChildren(
        session: MediaLibraryService.MediaLibrarySession,
        controller: MediaSession.ControllerInfo,
        parentId: String,
        params: MediaLibraryService.LibraryParams?,
    ): ListenableFuture<LibraryResult<ImmutableList<MediaItem>>> {
        val needsFallback = controller.maxCommandsForMediaItems <= 0
        if (needsFallback && TrackContextMenu.isMenu(parentId)) {
            fallbackMenus[controller]?.get(parentId)?.let { trackMenus[controller] = it }
        }
        val revision = readRevision.get()
        val children = onGetChildren(session, controller, parentId, 0, Int.MAX_VALUE, params)
        if (TrackContextMenu.isMenu(parentId)) return children
        return Futures.transform(children, { result ->
            val rows = result.value ?: return@transform result
            if (revision != readRevision.get()) return@transform result
            if (!needsFallback) {
                val selections = rows.mapNotNull { item ->
                    trackStarts[item.mediaId]?.let { item.mediaId to TrackSelection(item, it) }
                }.toMap()
                // Auto may unsubscribe while switching from the source to its player.
                if (selections.isNotEmpty()) autoTrackSelections[controller] = selections
                return@transform result
            }
            val menus = mutableMapOf<String, TrackContextMenu>()
            val items = rows.map { item ->
                val start = trackStarts[item.mediaId] ?: return@map item
                val track = serializedMediaItems[item.mediaId] ?: return@map item
                val menu = TrackContextMenu(item.mediaId, item, track, ::resourceUri, start::request)
                menus[menu.node.mediaId] = menu
                menu.node
            }
            if (menus.isEmpty()) return@transform result
            // Auto can unsubscribe from the source before requesting the selected menu.
            fallbackMenus[controller] = menus
            LibraryResult.ofItemList(items, params)
        }, MoreExecutors.directExecutor())
    }

    override fun onGetChildren(
        session: MediaLibraryService.MediaLibrarySession,
        browser: MediaSession.ControllerInfo,
        parentId: String,
        page: Int,
        pageSize: Int,
        params: MediaLibraryService.LibraryParams?,
    ): ListenableFuture<LibraryResult<com.google.common.collect.ImmutableList<MediaItem>>> {
        if (isClosed || page < 0 || pageSize <= 0) return Futures.immediateFuture(LibraryResult.ofError(LibraryResult.RESULT_ERROR_BAD_VALUE))
        if (TrackContextMenu.isMenu(parentId)) {
            val menu = trackMenus[browser]?.takeIf { it.node.mediaId == parentId }
                ?: return Futures.immediateFuture(LibraryResult.ofError(LibraryResult.RESULT_ERROR_BAD_VALUE))
            return trackRequest(browser, parentId, browseExecutor.submit<LibraryResult<ImmutableList<MediaItem>>> {
                val items = menu.items(userDataSnapshot())
                LibraryResult.ofItemList(pageItems(items, page, pageSize), params)
            })
        }
        browserSessions[browser] = session
        retainParent(browser, parentId)
        if (parentId in setOf("root", "node:home", "node:discover", "node:favorites") ||
            parentId.startsWith("browse:artist:")) {
            val items = libraryItems(parentId).items
            deliveredParents[parentId] = items.map { it.mediaId }
            return Futures.immediateFuture(LibraryResult.ofItemList(pageItems(items, page, pageSize), params))
        }
        if (parentId.startsWith("search:")) {
            SearchMediaCategory.entries.firstOrNull {
                it.resultKey == parentId.substringAfter(':').substringBefore('?')
            }?.let { search.retryFailed(parentId.substringAfter('?', ""), it) }
            return trackRequest(browser, parentId, searchCategoryItems(parentId, page, pageSize, params))
        }
        val result = SettableFuture.create<LibraryResult<ImmutableList<MediaItem>>>()
        val request = PendingBrowse(parentId, page, pageSize, params, result)
        browseExecutor.execute {
            if (isClosed || result.isDone) return@execute
            // A previous failure can still have a refresh queued when a list is reopened.
            parentReads[parentId]?.let(catalogReads::retryFailed)
            pendingBrowses.add(request)
            result.addListener({ pendingBrowses.remove(request) }, MoreExecutors.directExecutor())
            completeBrowse(request)
        }
        return trackRequest(browser, parentId, result)
    }

    override fun onGetItem(
        session: MediaLibraryService.MediaLibrarySession,
        browser: MediaSession.ControllerInfo,
        mediaId: String,
    ): ListenableFuture<LibraryResult<MediaItem>> = Futures.immediateFuture(
        (libraryItemsById[mediaId] ?: trackMenus[browser]?.item(mediaId)
            ?: fallbackMenus[browser]?.get(mediaId)?.node ?: autoTrackSelections[browser]?.get(mediaId)?.item)
            ?.let { LibraryResult.ofItem(it, null) }
            ?: LibraryResult.ofError(LibraryResult.RESULT_ERROR_BAD_VALUE),
    )

    override fun onSearch(
        session: MediaLibraryService.MediaLibrarySession,
        browser: MediaSession.ControllerInfo,
        query: String,
        params: MediaLibraryService.LibraryParams?,
    ): ListenableFuture<LibraryResult<Void>> {
        browserSessions[browser] = session
        controllerSearches.put(browser, query)?.takeIf { it != query }?.let { previous ->
            parentConsumers[browser]?.toList()?.filter {
                it.startsWith("search:") && it.substringAfter('?', "") == previous
            }?.forEach { parent ->
                subscriptions[browser]?.remove(parent)
                releaseParent(browser, parent)
                activeRequests.filterValues { it.first == browser && it.second == parent }.keys.toList().forEach { it.cancel(false) }
            }
            releaseSearchIfUnused(previous)
        }
        search.retryFailed(query)
        val results = search.start(query)
        session.notifySearchResultChanged(browser, query, results.size, params)
        results.forEach { (category, result) ->
            result.addListener({
                mainHandler.post {
                    if (!isClosed && !result.isCancelled && search.isCurrent(query, category, result)) {
                        val itemCount = try {
                            JSONArray(Futures.getDone(result)).length()
                        } catch (_: Exception) {
                            return@post
                        }
                        session.notifyChildrenChanged(browser, "search:${category.resultKey}?$query",
                            itemCount + if (category == SearchMediaCategory.Tracks && itemCount > 0) 2 else 0, params)
                    }
                }
            }, MoreExecutors.directExecutor())
        }
        return Futures.immediateFuture(LibraryResult.ofVoid(params))
    }

    override fun onGetSearchResult(
        session: MediaLibraryService.MediaLibrarySession,
        browser: MediaSession.ControllerInfo,
        query: String,
        page: Int,
        pageSize: Int,
        params: MediaLibraryService.LibraryParams?,
    ): ListenableFuture<LibraryResult<com.google.common.collect.ImmutableList<MediaItem>>> {
        if (page < 0 || pageSize <= 0) return Futures.immediateFuture(LibraryResult.ofError(LibraryResult.RESULT_ERROR_BAD_VALUE))
        return Futures.immediateFuture(LibraryResult.ofItemList(searchItems(query).drop(
            (page.toLong() * pageSize).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()).take(pageSize), params))
    }

    fun resolveLibraryMediaItem(mediaId: String): JSONObject? = serializedMediaItems[mediaId]?.let(::JSONObject)

    // An unfinished future keeps the host's loading UI active without blocking the browse worker.
    private fun completeBrowse(request: PendingBrowse) {
        if (isClosed || request.result.isDone) return
        val revision = readRevision.get()
        try {
            val children = libraryItems(request.parentId)
            if (revision != readRevision.get()) return
            if (!children.isLoading || children.items.isNotEmpty()) {
                deliveredParents[request.parentId] = mediaIds(children.items)
                deliveredValues[request.parentId] = contentIdentity(children.items)
                request.result.set(LibraryResult.ofItemList(pageItems(children.items, request.page, request.pageSize), request.params))
            }
        } catch (error: Exception) {
            request.result.set(LibraryResult.ofError(LibraryResult.RESULT_ERROR_UNKNOWN))
        }
    }

    // Owners survive first delivery until unsubscribe, disconnect, replacement or cancellation.
    private fun retainParent(controller: MediaSession.ControllerInfo, parent: String): Unit = synchronized(parentOwnership) {
        parentConsumers.computeIfAbsent(controller) { ConcurrentHashMap.newKeySet() }.add(parent)
    }

    private fun releaseParent(controller: MediaSession.ControllerInfo, parent: String): Unit = synchronized(parentOwnership) {
        parentConsumers[controller]?.remove(parent)
        if (parentConsumers.values.any { parent in it }) return
        val read = parentReads.remove(parent)
        if (read != null && read !in parentReads.values) {
            catalogReads.release(read)
            catalogSnapshots.remove(read)
        }
        deliveredParents.remove(parent)
        pendingChanges.remove(parent)
        deliveredValues.remove(parent)
        mediaProjections.remove(parent)?.releasePlaybackEntries()
        if (parent.startsWith("search:")) releaseSearchIfUnused(parent.substringAfter('?', ""))
    }

    private fun releaseSearchIfUnused(query: String) {
        if (query in controllerSearches.values || parentConsumers.values.any { parents ->
            parents.any { it.startsWith("search:") && it.substringAfter('?', "") == query }
        }) return
        search.release(query)
    }

    private fun <Value> trackRequest(controller: MediaSession.ControllerInfo, parent: String,
        result: ListenableFuture<Value>): ListenableFuture<Value> {
        activeRequests[result] = controller to parent
        result.addListener({
            activeRequests.remove(result)
            if (result.isCancelled && subscriptions[controller]?.contains(parent) != true &&
                activeRequests.values.none { it.first == controller && it.second == parent }) {
                releaseParent(controller, parent)
            }
        }, MoreExecutors.directExecutor())
        return result
    }

    private fun updateParents(parents: Set<String>) {
        if (isClosed) return
        val revision = readRevision.get()
        browseExecutor.execute {
            if (isClosed || revision != readRevision.get()) return@execute
            parents.filter(deliveredParents::containsKey).forEach { parent ->
                try {
                    val children = libraryItems(parent)
                    if (revision != readRevision.get() || (children.isLoading && children.items.isEmpty())) return@forEach
                    val identity = contentIdentity(children.items)
                    if (deliveredValues[parent] == identity) return@forEach
                    deliveredValues[parent] = identity
                    deliveredParents[parent] = mediaIds(children.items)
                    scheduleContentChange(parent, children.items.size, revision)
                } catch (_: Exception) { /* A refresh failure retains already delivered media. */ }
            }
            pendingBrowses.filter { it.parentId in parents }.forEach(::completeBrowse)
        }
    }

    // Each token has its own Media3 subscriptions, even though both share the catalog cache.
    private fun notifyBrowserSessions(parent: String, count: Int) {
        browserSessions.values.toSet().forEach { notifyContentChanged(it, parent, count) }
    }

    // Deliver only the latest count when several snapshots precede the next host callback.
    private fun scheduleContentChange(parent: String, count: Int, revision: Long) {
        if (pendingChanges.put(parent, count) != null) return
        mainHandler.post {
            if (isClosed || revision != readRevision.get()) return@post
            val latestCount = pendingChanges.remove(parent) ?: return@post
            if (deliveredParents.containsKey(parent)) notifyBrowserSessions(parent, latestCount)
        }
    }

    private fun contentIdentity(items: List<MediaItem>): List<String> = if (items is MediaProjection) items.content
        else items.filterNot { it.mediaId.startsWith("action:") }.map { serializedMediaItems[it.mediaId] ?: it.mediaId }

    private fun mediaIds(items: List<MediaItem>): List<String> = if (items is MediaProjection) items.mediaIds else items.map { it.mediaId }

    private fun pageItems(items: List<MediaItem>, page: Int, pageSize: Int): List<MediaItem> {
        val start = (page.toLong() * pageSize).coerceAtMost(items.size.toLong()).toInt()
        val end = (start.toLong() + pageSize).coerceAtMost(items.size.toLong()).toInt()
        return items.subList(start, end)
    }

    private fun catalogValue(parentId: String, read: LibraryRead): String? = synchronized(parentOwnership) {
        if (isClosed || parentConsumers.values.none { parentId in it }) return null
        val previous = parentReads.put(parentId, read)
        if (previous != null && previous != read && previous !in parentReads.values) {
            catalogReads.release(previous)
            catalogSnapshots.remove(previous)
        }
        val value = catalogReads.results(read)
        return if (value.isDone) Futures.getDone(value) else null
    }

    private fun catalogSnapshot(parentId: String, read: LibraryRead): JSONObject? {
        val source = catalogValue(parentId, read) ?: return null
        return catalogSnapshots.compute(read) { _, previous ->
            previous?.takeIf { it.first == source } ?: (source to JSONObject(source))
        }!!.second
    }

    // Library boundary mapping and serialized playback references.
    // Legacy Auto uses separate browser and transport connections from the same app.
    private fun resolveAutoPlaybackItem(controller: MediaSession.ControllerInfo, mediaId: String): MediaItem? {
        if (!controller.isTrusted) return null
        fun belongsToController(owner: MediaSession.ControllerInfo): Boolean =
            owner.packageName == controller.packageName && owner.uid == controller.uid
        return if (TrackContextMenu.isAction(mediaId)) {
            trackMenus.entries.firstNotNullOfOrNull { (owner, menu) ->
                if (belongsToController(owner)) menu.playbackItem(mediaId) else null
            }
        } else {
            autoTrackSelections.entries.firstNotNullOfOrNull { (owner, tracks) ->
                if (belongsToController(owner)) tracks[mediaId]?.item else null
            }
        }
    }

    private fun libraryItem(
        id: String,
        title: String,
        playable: Boolean,
        subtitle: String? = null,
        artworkUri: String? = null,
        browsableStyle: Int? = null,
        iconResource: Int? = null,
    ): MediaItem = MediaItem.Builder()
        .setMediaId(id)
        .setMediaMetadata(
            MediaMetadata.Builder()
                .setTitle(title)
                .setSubtitle(subtitle)
                .setArtworkUri(artworkUri?.let(android.net.Uri::parse) ?: iconResource?.let(::resourceUri))
                .setIsBrowsable(!playable)
                .setIsPlayable(playable)
                .setExtras(browsableStyle?.let { style ->
                    Bundle().apply { putInt(MediaConstants.EXTRAS_KEY_CONTENT_STYLE_BROWSABLE, style) }
                })
                .build(),
        )
        .build()
        .also { libraryItemsById[id] = it }

    private fun resourceUri(resourceId: Int): android.net.Uri = android.net.Uri.Builder()
        .scheme(ContentResolver.SCHEME_ANDROID_RESOURCE)
        .authority(context.resources.getResourcePackageName(resourceId))
        .appendPath(context.resources.getResourceTypeName(resourceId))
        .appendPath(context.resources.getResourceEntryName(resourceId))
        .build()

    private fun libraryItems(parentId: String): LibraryChildren = when (parentId) {
        "root" -> LibraryChildren(listOf(
            libraryItem("node:home", "Home", false, iconResource = R.drawable.home),
            libraryItem("node:discover", "Entdecken", false, iconResource = R.drawable.explore),
            libraryItem("node:playlists", "Playlists", false, browsableStyle = MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM, iconResource = R.drawable.playlist_play),
            libraryItem("node:favorites", "Favoriten", false, iconResource = R.drawable.favorite),
        ))
        "node:home" -> LibraryChildren(homeItems())
        "node:discover" -> LibraryChildren(discoverItems())
        "node:playlists" -> playlistItems()
        "node:favorites" -> LibraryChildren(favoriteCategoryItems())
        "home:recommendations" -> recommendationItems(parentId, "user_recommendations", "track")
        "home:favoriteGenres" -> recommendationItems(parentId, "user_genre_playlists_monthly", "playlist", 9, true)
        "home:playlistSuggestions" -> recommendationItems(parentId, "user_artist_playlists_monthly", "playlist", normalizePlaylistNames = true)
        "home:topTracks" -> recommendationItems(parentId, "user_top_tracks_monthly", "track")
        "home:topArtists" -> recommendationItems(parentId, "user_top_artists_monthly", "artist")
        "home:artistRecommendations" -> recommendationItems(parentId, "user_artist_recommendations", "artist")
        "home:topAlbums" -> recommendationItems(parentId, "user_top_albums_monthly", "album")
        "home:albumRecommendations" -> recommendationItems(parentId, "user_album_recommendations", "album")
        "home:rediscovery" -> recommendationItems(parentId, "user_rediscovery_tracks", "track")
        "home:recent" -> catalogItems(parentId, LibraryRead(LibraryReadKind.Recent))
        "discover:artistRadio" -> discoverRecommendationItems(parentId, "global_artist_radio_playlists", "playlist")
        "discover:seasonal" -> discoverRecommendationItems(parentId, "global_seasonal_playlists", "playlist")
        "discover:globalTracks" -> discoverRecommendationItems(parentId, "global_top_tracks", "track")
        "discover:globalArtists" -> discoverRecommendationItems(parentId, "global_top_artists", "artist")
        "discover:moods" -> discoverRecommendationItems(parentId, "global_mood_playlists", "playlist")
        "discover:genres" -> discoverRecommendationItems(parentId, "global_genre_playlists", "playlist")
        "discover:decades" -> discoverRecommendationItems(parentId, "global_decade_playlists", "playlist")
        "discover:globalAlbums" -> discoverRecommendationItems(parentId, "global_popular_artist_albums", "album")
        "favorites:tracks" -> userDataItems("tracks", "track", true)
        "favorites:albums" -> userDataItems("albums", "album")
        "favorites:playlists" -> userDataItems("playlists", "playlist")
        "favorites:artists" -> userDataItems("artists", "artist")
        else -> dynamicChildren(parentId)
    }

    private fun homeItems(): List<MediaItem> = listOf(
        libraryItem("home:recommendations", "Lied-Empfehlungen", false, iconResource = R.drawable.music_note_2),
        libraryItem("home:favoriteGenres", "Lieblingsgenres", false, browsableStyle = MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM, iconResource = R.drawable.genres),
        libraryItem("home:playlistSuggestions", "Playlist-Empfehlungen", false, browsableStyle = MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM, iconResource = R.drawable.playlist_play),
        libraryItem("home:topTracks", "Lieblingslieder", false, iconResource = R.drawable.music_note),
        libraryItem("home:topArtists", "Lieblingskünstler:innen", false, browsableStyle = MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM, iconResource = R.drawable.artist),
        libraryItem("home:artistRecommendations", "Künstler:innen-Empfehlungen", false, browsableStyle = MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM, iconResource = R.drawable.person_add),
        libraryItem("home:topAlbums", "Top-Alben", false, browsableStyle = MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM, iconResource = R.drawable.album),
        libraryItem("home:albumRecommendations", "Album-Empfehlungen", false, browsableStyle = MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM, iconResource = R.drawable.auto_awesome),
        libraryItem("home:rediscovery", "Lange nicht gehört", false, iconResource = R.drawable.history),
        libraryItem("home:recent", "Kürzlich gespielt", false, iconResource = R.drawable.music_history),
    )

    private fun favoriteCategoryItems(): List<MediaItem> = listOf(
        libraryItem("favorites:tracks", "Lieder", false, iconResource = R.drawable.music_note),
        libraryItem("favorites:albums", "Alben", false, browsableStyle = MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM, iconResource = R.drawable.album),
        libraryItem("favorites:playlists", "Playlists", false, browsableStyle = MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM, iconResource = R.drawable.playlist_play),
        libraryItem("favorites:artists", "Künstler:innen", false, browsableStyle = MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM, iconResource = R.drawable.artist),
    )

    private fun discoverItems(): List<MediaItem> = listOf(
        libraryItem("discover:artistRadio", "Das hören andere", false, browsableStyle = MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM, iconResource = R.drawable.groups),
        libraryItem("discover:seasonal", "Was jetzt passt", false, browsableStyle = MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM, iconResource = R.drawable.calendar_month),
        libraryItem("discover:globalTracks", "Track-Charts weltweit", false, iconResource = R.drawable.music_note),
        libraryItem("discover:globalArtists", "Künstler:innen-Charts", false, browsableStyle = MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM, iconResource = R.drawable.artist),
        libraryItem("discover:moods", "Musik für deine Stimmung", false, browsableStyle = MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM, iconResource = R.drawable.sentiment_satisfied),
        libraryItem("discover:genres", "Genres entdecken", false, browsableStyle = MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM, iconResource = R.drawable.genres),
        libraryItem("discover:decades", "Dekadenmixe", false, browsableStyle = MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM, iconResource = R.drawable.history_2),
        libraryItem("discover:globalAlbums", "Album-Empfehlungen", false, browsableStyle = MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM, iconResource = R.drawable.album),
    )

    // Track data belongs to the catalog detail read, never to the playlist overview.
    private fun playlistItems(): LibraryChildren {
        val data = userDataSnapshot()
        val playlists = data.optJSONArray("playlists") ?: JSONArray()
        val metadata = JSONArray()
        for (index in 0 until playlists.length()) {
            val playlist = playlists.optJSONObject(index) ?: continue
            val fields = playlist.keys().asSequence().filterNot { it == "items" || it == "is_loading_tracks" }
            metadata.put(JSONObject(playlist, fields.toList().toTypedArray()))
        }
        return LibraryChildren(mediaItemsFromJson("node:playlists", metadata.toString(), mediaType = "playlist"),
            data.optBoolean("is_loading_playlists"))
    }

    // Explorer folders preserve the media types and ordering of the native recommendation view.
    private fun discoverRecommendationItems(
        parentId: String,
        folderId: String,
        mediaType: String,
    ): LibraryChildren {
        val snapshot = catalogSnapshot(parentId, LibraryRead(LibraryReadKind.ExploreRecommendations))
            ?: return LibraryChildren(emptyList(), true)
        val folders = snapshot.getJSONArray("folders")
        val selected = JSONArray()
        var hasMatchingFolder = false
        var isLoading = false
        for (folderIndex in 0 until folders.length()) {
            val folder = folders.optJSONObject(folderIndex) ?: continue
            if (folder.optString("item_id") != folderId) continue
            hasMatchingFolder = true
            isLoading = isLoading || folder.optBoolean("is_loading")
            val items = folder.optJSONArray("items") ?: JSONArray()
            for (itemIndex in 0 until items.length()) {
                val item = items.optJSONObject(itemIndex) ?: continue
                if (item.optString("item_id").isBlank() || item.optString("provider").isBlank()) continue
                if (item.optString("media_type") == mediaType) selected.put(item)
            }
        }
        return LibraryChildren(
            mediaItemsFromJson(parentId, selected.toString(), includeTrackListActions = mediaType == "track", mediaType = mediaType),
            recommendationIsLoading(parentId, if (hasMatchingFolder) isLoading else snapshot.optBoolean("is_loading"),
                hasMatchingFolder, selected.length()),
        )
    }

    private fun recommendationItems(
        parentId: String,
        folderId: String,
        mediaType: String,
        limit: Int = Int.MAX_VALUE,
        normalizePlaylistNames: Boolean = false,
    ): LibraryChildren {
        val snapshot = catalogSnapshot(parentId, LibraryRead(LibraryReadKind.HomeRecommendations))
            ?: return LibraryChildren(emptyList(), true)
        val folders = snapshot.getJSONArray("folders")
        val folder = (0 until folders.length()).mapNotNull(folders::optJSONObject).firstOrNull {
            it.optString("item_id").equals(folderId, ignoreCase = true)
        } ?: return LibraryChildren(emptyList(), recommendationIsLoading(parentId, snapshot.optBoolean("is_loading"), false, 0))
        val items = folder.optJSONArray("items") ?: JSONArray()
        val selected = JSONArray()
        for (index in 0 until items.length()) {
            val item = items.optJSONObject(index) ?: continue
            if (item.optString("media_type") != mediaType || selected.length() >= limit) continue
            if (normalizePlaylistNames) {
                val name = item.optString("name")
                if (name.startsWith("Radio: ", ignoreCase = true)) {
                    selected.put(JSONObject(item.toString()).put("name", name.substring(7).trimStart()))
                    continue
                }
            }
            selected.put(item)
        }
        return LibraryChildren(mediaItemsFromJson(
            parentId,
            selected.toString(),
            includeTrackListActions = mediaType == "track",
            fallbackIconResource = if (folderId == "user_top_artists_monthly") R.drawable.favorite else null,
        ), recommendationIsLoading(parentId, folder.optBoolean("is_loading"), true, selected.length()))
    }

    private fun recommendationIsLoading(parentId: String, isLoading: Boolean, hasMatchingFolder: Boolean, count: Int): Boolean {
        val read = parentReads[parentId] ?: return isLoading
        if (count == 0 && isLoading) catalogReads.failure(read)?.let { throw IllegalStateException("Recommendation read failed", it) }
        return isLoading && (hasMatchingFolder || !catalogReads.hasConfirmedRecommendationFolders(read))
    }

    // Private and provider playlist contents share the native cache/online observation.
    private fun dynamicChildren(parentId: String): LibraryChildren = when {
        parentId.startsWith("browse:album:") -> referencedItems(parentId, parentId, LibraryReadKind.AlbumTracks)
        parentId.startsWith("browse:playlist:") -> referencedItems(parentId, parentId, LibraryReadKind.PlaylistTracks)
        parentId.startsWith("browse:artist:") -> LibraryChildren(artistChildren(parentId))
        parentId.startsWith("artistAlbums:") -> referencedItems(parentId, parentId.removePrefix("artistAlbums:"), LibraryReadKind.ArtistAlbums)
        parentId.startsWith("artistTopTracks:") -> referencedItems(parentId, parentId.removePrefix("artistTopTracks:"), LibraryReadKind.ArtistTopTracks)
        parentId.startsWith("similarArtists:") -> referencedItems(parentId, parentId.removePrefix("similarArtists:"), LibraryReadKind.SimilarArtists)
        else -> LibraryChildren(emptyList())
    }

    private fun searchItems(query: String): List<MediaItem> {
        if (query.isBlank()) return emptyList()
        search.start(query)
        return SearchMediaCategory.entries.map { category ->
            val iconResource = when (category) {
                SearchMediaCategory.Tracks -> R.drawable.music_note
                SearchMediaCategory.Albums -> R.drawable.album
                SearchMediaCategory.Playlists -> R.drawable.playlist_play
                SearchMediaCategory.Artists -> R.drawable.artist
            }
            libraryItem("search:${category.resultKey}?$query", category.title, false,
                iconResource = iconResource)
        }
    }

    private fun searchCategoryItems(
        parentId: String,
        page: Int,
        pageSize: Int,
        params: MediaLibraryService.LibraryParams?,
    ): ListenableFuture<LibraryResult<ImmutableList<MediaItem>>> {
        val categoryKey = parentId.substringAfter(':').substringBefore('?')
        val category = SearchMediaCategory.entries.firstOrNull { it.resultKey == categoryKey }
            ?: return Futures.immediateFuture(LibraryResult.ofError(LibraryResult.RESULT_ERROR_BAD_VALUE))
        if (page < 0 || pageSize <= 0) return Futures.immediateFuture(LibraryResult.ofError(LibraryResult.RESULT_ERROR_BAD_VALUE))
        val query = parentId.substringAfter('?', "")
        val result: ListenableFuture<LibraryResult<ImmutableList<MediaItem>>> = Futures.transform(
            Futures.nonCancellationPropagating(search.results(query, category)), { serializedItems ->
            val items = mediaItemsFromJson(parentId, serializedItems,
                includeTrackListActions = category == SearchMediaCategory.Tracks, mediaType = category.mediaType)
            if (!isClosed) deliveredParents[parentId] = mediaIds(items)
            LibraryResult.ofItemList(pageItems(items, page, pageSize), params)
        }, browseExecutor)
        return Futures.catching(result, Exception::class.java, {
            LibraryResult.ofError(LibraryResult.RESULT_ERROR_UNKNOWN)
        }, MoreExecutors.directExecutor())
    }

    private fun userDataItems(category: String, mediaType: String, includeTrackListActions: Boolean = false): LibraryChildren {
        val data = userDataSnapshot()
        val items = data.optJSONObject("favorites")?.optJSONArray(category)
        return LibraryChildren(mediaItemsFromJson("favorites:$category", items?.toString(), includeTrackListActions, mediaType = mediaType),
            data.optBoolean("is_loading_favorites"))
    }

    private fun userDataSnapshot(): JSONObject {
        val source = query("getUserData", null)
            ?: return JSONObject().put("is_loading_favorites", true).put("is_loading_playlists", true)
        return (userDataProjection?.takeIf { it.first == source }
            ?: (source to JSONObject(source)).also { userDataProjection = it }).second
    }

    private fun referencedItems(parentId: String, referenceId: String, kind: LibraryReadKind): LibraryChildren {
        parentReads[parentId]?.takeIf { it.kind == kind }?.let { return catalogItems(parentId, it) }
        val reference = serializedMediaItems[referenceId] ?: return LibraryChildren(emptyList())
        val item = JSONObject(reference)
        val original = LibraryRead(kind, item.getString("item_id"), item.getString("provider"))
        if (kind != LibraryReadKind.ArtistAlbums) return catalogItems(parentId, original)

        // Search and recommendation summaries can omit the artist's provider mappings.
        val artist = if (original.provider == "library" && item.optJSONArray("provider_mappings").let { it == null || it.length() == 0 }) {
            try {
                catalogSnapshot(parentId, original.copy(kind = LibraryReadKind.Artist))
                    ?: return LibraryChildren(emptyList(), true)
            } catch (_: java.util.concurrent.ExecutionException) {
                item
            }
        } else item
        return catalogItems(parentId, artistAlbumsRead(artist, original))
    }

    // Library artist IDs only return saved albums. Match the detail page's provider selection.
    private fun artistAlbumsRead(artist: JSONObject, original: LibraryRead): LibraryRead {
        val provider = original.provider
        val mappings = artist.optJSONArray("provider_mappings") ?: JSONArray()
        val available = (0 until mappings.length()).mapNotNull(mappings::optJSONObject).filter {
            it.optBoolean("available", true) && it.optString("item_id").isNotBlank() &&
                it.optString("provider_instance").isNotBlank() && it.optString("provider_instance") != "library" &&
                it.optString("provider_domain") != "library"
        }
        val mapping = if (provider == "library" && available.isNotEmpty()) {
            val preferred = if (available.size > 1) query("getSessionSettings", null)?.let(::JSONObject)
                ?.optJSONObject("preferredProvider") else null
            available.firstOrNull { it.optString("provider_instance") == preferred?.optString("providerInstance") }
                ?: available.firstOrNull { it.optString("provider_domain") == preferred?.optString("providerDomain") }
                ?: available.first()
        } else available.firstOrNull {
            it.optString("provider_instance") == provider || it.optString("provider_domain") == provider
        }
        return if (mapping == null) original else
            original.copy(itemId = mapping.getString("item_id"), provider = mapping.getString("provider_instance"))
    }

    private fun catalogItems(parentId: String, read: LibraryRead): LibraryChildren {
        val value = catalogValue(parentId, read) ?: return LibraryChildren(emptyList(), true)
        return LibraryChildren(mediaItemsFromJson(
            parentId,
            value,
            includeTrackListActions = read.kind.mediaType == "track",
            mediaType = read.kind.mediaType,
        ), catalogReads.shouldWaitForEmptyResult(read))
    }

    private fun artistChildren(parentId: String): List<MediaItem> {
        if (!serializedMediaItems.containsKey(parentId)) return emptyList()
        return listOf(
            libraryItem("artistRadio:$parentId", "Artist-Radio", true, iconResource = R.drawable.radio),
            libraryItem("artistAlbums:$parentId", "Alben", false,
                browsableStyle = MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM, iconResource = R.drawable.album),
            libraryItem("similarArtists:$parentId", "Ähnliche Artists", false,
                browsableStyle = MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM, iconResource = R.drawable.artist),
            libraryItem("artistTopTracks:$parentId", "Top-Tracks", false, iconResource = R.drawable.music_note),
        )
    }

    private fun mediaItemsFromJson(
        parentId: String,
        serializedItems: String?,
        includeTrackListActions: Boolean = false,
        fallbackIconResource: Int? = null,
        mediaType: String? = null,
    ): List<MediaItem> {
        val source = serializedItems ?: "[]"
        return mediaProjections.compute(parentId) { _, previous ->
            if (previous != null && previous.source == source && previous.includeTrackListActions == includeTrackListActions &&
                previous.fallbackIconResource == fallbackIconResource && previous.mediaType == mediaType) previous
            else MediaProjection(source, includeTrackListActions, fallbackIconResource, mediaType).also { previous?.releasePlaybackEntries() }
        }!!
    }

    private fun materializeMediaItem(item: JSONObject, mediaId: String, fallbackIconResource: Int?): MediaItem {
        val mediaType = item.optString("media_type")
        val itemId = item.optString("item_id").ifEmpty { item.optString("uri") }
        return MediaItem.Builder()
            .setMediaId(mediaId)
            .setMediaMetadata(
                MediaMetadata.Builder()
                    .setTitle(item.optString("name", itemId))
                    .setArtist(itemArtists(item))
                    .setArtworkUri(MediaArtworkContentProvider.retainRevision(libraryItemsById[mediaId]?.mediaMetadata?.artworkUri, artworkUri(item)?.let(android.net.Uri::parse)) ?: resourceUri(fallbackIconResource ?: when (mediaType) {
                        "track" -> R.drawable.play_arrow
                        "album" -> R.drawable.album
                        "playlist" -> R.drawable.playlist_play
                        "artist" -> R.drawable.artist
                        else -> R.drawable.music_note
                    }))
                    .setIsPlayable(mediaType == "track")
                    .setIsBrowsable(mediaType != "track")
                    .apply {
                        if (mediaType == "track") setSupportedCommands(listOf(TrackContextMenu.openCommand.customAction))
                    }
                    .build(),
            )
            .build().also { libraryItemsById[mediaId] = it }
    }

    private fun createTrackListActions(tracks: JSONArray): List<MediaItem> {
        val playId = "action:play:${identifierSequence.incrementAndGet()}"
        val shuffleId = "action:shuffle:${identifierSequence.incrementAndGet()}"
        val serialized = tracks.toString()
        serializedTrackLists[playId] = serialized
        serializedTrackLists[shuffleId] = serialized
        return listOf(
            libraryItem(playId, "Abspielen", true, "${tracks.length()} Tracks", iconResource = R.drawable.play_arrow),
            libraryItem(shuffleId, "Zufällige Wiedergabe", true, "${tracks.length()} Tracks", iconResource = R.drawable.shuffle),
        )
    }

    private fun itemArtists(item: JSONObject): String? = item.optJSONArray("artists")
        ?.let { artists -> (0 until artists.length()).mapNotNull(artists::optJSONObject) }
        ?.joinToString(", ") { artist -> artist.optString("name") }
        ?.takeIf(String::isNotBlank)

    private fun artworkUri(item: JSONObject): String? {
        return MediaArtworkContentProvider.buildUri(item)
    }
}

