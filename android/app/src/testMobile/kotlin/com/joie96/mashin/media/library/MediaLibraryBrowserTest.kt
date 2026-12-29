package com.joie96.mashin.media.library

import android.os.Bundle
import android.os.Looper
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.session.LibraryResult
import androidx.media3.session.MediaConstants
import androidx.media3.session.MediaLibraryService.MediaLibrarySession
import androidx.media3.session.MediaSession
import androidx.media3.session.SessionResult
import com.joie96.mashin.media.session.PlaybackCommandKind
import com.joie96.mashin.media.session.PlaybackRequest
import com.joie96.mashin.media.session.PlaybackSessionCallback
import com.joie96.mashin.media.session.PlaybackSnapshot
import com.joie96.mashin.media.session.PlaybackStatus
import com.joie96.mashin.media.session.RustSessionPlayer
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import com.google.common.util.concurrent.SettableFuture
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.LooperMode

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
@LooperMode(LooperMode.Mode.PAUSED)
class MediaLibraryBrowserTest {
    private val queryFixture = BlockingSearchFixture()
    private val folders = JSONArray()
    private val requests = mutableListOf<PlaybackRequest>()
    private val contentChanges = mutableListOf<Pair<String, Int>>()
    private val notifiedSessions = mutableListOf<MediaLibrarySession>()
    private val references = mutableListOf<Pair<String, JSONObject>>()
    private val recommendationViews = mutableListOf<String>()
    private val results = mutableMapOf<String, JSONArray>()
    @Volatile private var isLoadingRecommendations = false
    @Volatile private var userData = JSONObject()
    private var playbackCompletion: ListenableFuture<*> = Futures.immediateVoidFuture()
    private lateinit var browser: MediaLibraryBrowser
    private lateinit var player: RustSessionPlayer
    private lateinit var session: MediaLibrarySession
    private val controller = MediaSession.ControllerInfo.createTestOnlyControllerInfo(
        "com.google.android.projection.gearhead", 1, 1000, 0, 0, true, Bundle.EMPTY, true)

    // The native query boundary is replaced without changing browsing or playback dispatch.
    @Before
    fun initialize() {
        val context = RuntimeEnvironment.getApplication()
        val queryCore: (String, String?) -> String? = { kind, argument ->
            if (kind == "recommendations") {
                recommendationViews.add(JSONObject(checkNotNull(argument)).getString("view"))
                JSONObject().put("folders", folders).put("is_loading", isLoadingRecommendations).toString()
            } else if (kind == "getSessionSettings") {
                """{"preferredProvider":{"providerInstance":"preferred","providerDomain":"service"}}"""
            } else if (kind == "getUserData") {
                userData.toString()
            } else if (kind == "recentlyPlayedTracks") {
                "[]"
            } else {
                val reference = JSONObject(checkNotNull(argument))
                references.add(kind to reference)
                val result = results["$kind:${reference.getString("itemId")}"]
                if (kind == "artist") result?.getJSONObject(0)?.toString() else result?.toString() ?: "[]"
            }
        }
        browser = MediaLibraryBrowser(context, query = queryCore,
            notifyContentChanged = { target, parent, count ->
                notifiedSessions.add(target)
                contentChanges.add(parent to count)
            },
            catalogQuery = { kind, argument -> Futures.immediateFuture(checkNotNull(queryCore(kind, argument))) }) {
            request -> requests.add(request); playbackCompletion
        }
        player = RustSessionPlayer({ Futures.immediateVoidFuture() }, browser::startPlayback, browser::resolveLibraryMediaItem)
        session = MediaLibrarySession.Builder(context, player, browser)
            .setCommandButtonsForMediaItems(listOf(browser.trackMenuButton)).build()
    }

    @After
    fun shutdown() {
        session.release()
        player.release()
        browser.close()
        queryFixture.close()
    }

    // Auto opens a separate menu while the track row keeps its original list playback.
    @Test
    fun trackMenuTargetsOnlyTheSelectedTrackAndSurvivesLeavingTheSourceList() {
        val tracks = JSONArray().put(item("first", "track")).put(item("second", "track")).put(item("third", "track"))
        userData = JSONObject().put("favorites", JSONObject().put("tracks", tracks))
        val callback = PlaybackSessionCallback("com.joie96.mashin", browser) { error("Unexpected session command") }
        // Media3's controller test factory otherwise hardcodes a host with no inline actions.
        org.robolectric.util.ReflectionHelpers.setField(controller, "maxCommandsForMediaItems", 1)
        val rows = checkNotNull(callback.onGetChildren(session, controller, "favorites:tracks", 0, 100, null)
            .get(5, TimeUnit.SECONDS).value)
        assertEquals(5, rows.size)
        val button = browser.trackMenuButton
        assertEquals("content", button.iconUri?.scheme)
        assertEquals("more_vert", button.iconUri?.lastPathSegment)
        assertTrue(rows.take(2).all { it.mediaMetadata.supportedCommands.isEmpty() })
        val command = checkNotNull(button.sessionCommand)
        assertTrue(rows.drop(2).all { it.mediaMetadata.supportedCommands == listOf(command.customAction) })
        val selected = rows[3]
        assertTrue(callback.onConnect(session, controller).availableSessionCommands.contains(command))
        val args = Bundle().apply { putString(MediaConstants.EXTRA_KEY_MEDIA_ID, selected.mediaId) }
        val result = callback.onCustomCommand(session, controller, command, args).get()
        assertEquals(SessionResult.RESULT_SUCCESS, result.resultCode)
        val nodeId = checkNotNull(result.extras.getString("androidx.media.utils.extras.KEY_CUSTOM_BROWSER_ACTION_RESULT_BROWSE_NODE"))
        val node = checkNotNull(callback.onGetItem(session, controller, nodeId).get().value)
        assertEquals("second", node.mediaMetadata.title)
        assertEquals(true, node.mediaMetadata.isBrowsable)
        assertEquals(false, node.mediaMetadata.isPlayable)
        assertTrue(requests.isEmpty())

        browser.startPlayback(selected.mediaId).get()
        val queued = JSONObject(requests.single().arguments).getJSONObject("request").getJSONArray("mediaItems")
        assertEquals(listOf("second", "third"), (0 until queued.length()).map { queued.getJSONObject(it).getString("item_id") })
        callback.onUnsubscribe(session, controller, "favorites:tracks").get()
        val actions = children(nodeId)
        assertEquals(listOf("Abspielen", "Radio starten", "Als Nächstes spielen", "Als Letztes spielen", "Favorit entfernen"),
            actions.map { it.mediaMetadata.title })
        assertEquals(listOf("play_arrow", "radio", "play_next", "last_page", "favorite_fill1"),
            actions.map { it.mediaMetadata.artworkUri?.lastPathSegment })
        assertTrue(actions.all { it.mediaMetadata.isPlayable == true && it.mediaMetadata.supportedCommands.isEmpty() })
        assertEquals(1, requests.size)
        for ((index, action) in actions.withIndex()) {
            browser.startPlayback(action.mediaId).get()
            val request = requests.last()
            val payload = JSONObject(request.arguments)
            val arguments = payload.optJSONObject("request") ?: payload
            val items = arguments.getJSONArray("mediaItems")
            assertEquals(1, items.length())
            assertEquals("second", items.getJSONObject(0).getString("item_id"))
            when (index) {
                1 -> assertEquals(PlaybackCommandKind.StartRadio, request.kind)
                4 -> {
                    assertEquals(PlaybackCommandKind.SetUserDataFavorites, request.kind)
                    assertFalse(arguments.getBoolean("favorite"))
                }
                else -> {
                    assertEquals(PlaybackCommandKind.QueuePlayMedia, request.kind)
                    assertEquals(mapOf(0 to "replace", 2 to "next", 3 to "add")[index], arguments.getString("option"))
                }
            }
        }
        userData = JSONObject().put("favorites", JSONObject().put("tracks", JSONArray()))
        val addFavorite = children(nodeId).last()
        assertEquals("Favorit hinzufügen", addFavorite.mediaMetadata.title)
        browser.startPlayback(addFavorite.mediaId).get()
        assertTrue(JSONObject(requests.last().arguments).getBoolean("favorite"))
        browser.onCoreEvent("session_changed")
        assertEquals(LibraryResult.RESULT_ERROR_BAD_VALUE, callback.onGetItem(session, controller, nodeId).get().resultCode)
        assertThrows(java.util.concurrent.ExecutionException::class.java) { browser.startPlayback(actions.first().mediaId).get() }
    }

    @Test
    fun directAutoTrackSelectionStartsAfterTheHostLeavesTheList() {
        userData = JSONObject().put("favorites", JSONObject().put("tracks",
            JSONArray().put(item("first", "track")).put(item("second", "track")).put(item("third", "track"))))
        val callback = PlaybackSessionCallback("com.joie96.mashin", browser) { error("Unexpected session command") }
        org.robolectric.util.ReflectionHelpers.setField(controller, "maxCommandsForMediaItems", 1)
        val rows = checkNotNull(callback.onGetChildren(session, controller, "favorites:tracks", 0, 100, null)
            .get(5, TimeUnit.SECONDS).value)
        val selected = rows[3]
        callback.onUnsubscribe(session, controller, "favorites:tracks").get()

        assertTrue(selected.mediaMetadata.isPlayable == true && selected.mediaMetadata.isBrowsable == false)
        assertEquals(selected, callback.onGetItem(session, controller, selected.mediaId).get().value)
        assertAutoPlaybackSelection(callback, selected, PlaybackCommandKind.QueuePlayMedia)
        val tracks = JSONObject(requests.single().arguments).getJSONObject("request").getJSONArray("mediaItems")
        assertEquals(listOf("second", "third"), (0 until tracks.length()).map { tracks.getJSONObject(it).getString("item_id") })

        callback.onDisconnected(session, controller)
        assertEquals(LibraryResult.RESULT_ERROR_BAD_VALUE, callback.onGetItem(session, controller, selected.mediaId).get().resultCode)
    }

    @Test
    fun autoMenuPlaybackPublishesTheTrackInBothMenuModes() {
        userData = JSONObject().put("favorites", JSONObject().put("tracks", JSONArray().put(item("track", "track"))))
        val callback = PlaybackSessionCallback("com.joie96.mashin", browser) { error("Unexpected session command") }
        for (limit in listOf(0, 1)) {
            org.robolectric.util.ReflectionHelpers.setField(controller, "maxCommandsForMediaItems", limit)
            val row = checkNotNull(callback.onGetChildren(session, controller, "favorites:tracks", 0, 100, null)
                .get(5, TimeUnit.SECONDS).value).last()
            val menuId = if (limit == 0) row.mediaId else {
                val args = Bundle().apply { putString(MediaConstants.EXTRA_KEY_MEDIA_ID, row.mediaId) }
                val result = callback.onCustomCommand(session, controller, TrackContextMenu.openCommand, args).get()
                assertEquals(SessionResult.RESULT_SUCCESS, result.resultCode)
                checkNotNull(result.extras.getString("androidx.media.utils.extras.KEY_CUSTOM_BROWSER_ACTION_RESULT_BROWSE_NODE"))
            }
            callback.onUnsubscribe(session, controller, "favorites:tracks").get()
            val actions = checkNotNull(callback.onGetChildren(session, controller, menuId, 0, 100, null)
                .get(5, TimeUnit.SECONDS).value)
            assertTrue(requests.isEmpty())
            val playbackActions = actions.filter { it.mediaMetadata.title in setOf("Ab hier Abspielen", "Abspielen", "Radio starten") }
            assertEquals(if (limit == 0) 3 else 2, playbackActions.size)
            for (action in playbackActions) {
                assertTrue(action.mediaMetadata.isPlayable == true && action.mediaMetadata.isBrowsable == false)
                val kind = if (action.mediaMetadata.title == "Radio starten") PlaybackCommandKind.StartRadio
                    else PlaybackCommandKind.QueuePlayMedia
                assertAutoPlaybackSelection(callback, action, kind, expectedTitle = "track", expectedArtwork = row.mediaMetadata.artworkUri)
                requests.clear()
            }
        }
    }

    @Test
    fun menuRejectsNonTracksAndUntrustedControllers() {
        val callback = PlaybackSessionCallback("com.joie96.mashin", browser) { error("Unexpected session command") }
        val command = TrackContextMenu.openCommand
        val args = Bundle().apply { putString(MediaConstants.EXTRA_KEY_MEDIA_ID, children("root").first().mediaId) }
        assertEquals(SessionResult.RESULT_ERROR_BAD_VALUE, callback.onCustomCommand(session, controller, command, args).get().resultCode)
        val untrusted = MediaSession.ControllerInfo.createTestOnlyControllerInfo(
            "com.google.android.projection.gearhead", 1, 2000, 0, 0, false, Bundle.EMPTY, true)
        assertFalse(callback.onConnect(session, untrusted).availableSessionCommands.contains(command))
        assertEquals(SessionResult.RESULT_ERROR_PERMISSION_DENIED, callback.onCustomCommand(session, untrusted, command, args).get().resultCode)
        assertTrue(requests.isEmpty())
    }

    // Only automotive controllers must receive complete lists regardless of the previous offset.
    @Test
    fun autoOpensEachTrackListAtTheBeginningWhileOtherBrowsersKeepPaging() {
        val callback = PlaybackSessionCallback("com.joie96.mashin", browser) { error("Unexpected session command") }
        val playlists = JSONArray()
        for (name in listOf("first", "second")) {
            playlists.put(item(name, "playlist"))
            results["playlistTracks:$name"] = JSONArray().apply {
                repeat(100) { put(item("$name-$it", "track")) }
            }
        }
        userData = JSONObject().put("playlists", playlists)
        val parents = children("node:playlists")
        val first = checkNotNull(callback.onGetChildren(session, controller, parents.first().mediaId, 0, 1000, null)
            .get(5, TimeUnit.SECONDS).value)
        assertEquals("first-99", first.last().mediaMetadata.title)
        callback.onUnsubscribe(session, controller, parents.first().mediaId).get()
        val second = checkNotNull(callback.onGetChildren(session, controller, parents.last().mediaId, 8, 10, null)
            .get(5, TimeUnit.SECONDS).value)
        assertEquals(listOf("Abspielen", "Zufällige Wiedergabe", "second-0"), second.take(3).map { it.mediaMetadata.title })
        assertEquals("second-99", second.last().mediaMetadata.title)
        val other = MediaSession.ControllerInfo.createTestOnlyControllerInfo("other", 2, 1001, 0, 0, true, Bundle.EMPTY, true)
        val page = checkNotNull(callback.onGetChildren(session, other, parents.last().mediaId, 8, 10, null)
            .get(5, TimeUnit.SECONDS).value)
        assertEquals(second.subList(80, 90).map { it.mediaMetadata.title }, page.map { it.mediaMetadata.title })
        assertTrue(page.all { it.mediaMetadata.isPlayable == true })
    }

    // Discover categories preserve the Flutter feed order and expose their actual media.
    @Test
    fun paginationMaterializesOnlyRequestedTracksAndReusesUnchangedProjections() {
        val tracks = JSONArray().apply { repeat(200) { put(item("track-$it", "track")) } }
        userData = JSONObject().put("is_loading_favorites", false).put("favorites", JSONObject().put("tracks", tracks))
        val first = checkNotNull(browser.onGetChildren(session, controller, "favorites:tracks", 0, 5, null).get(5, TimeUnit.SECONDS).value)
        assertEquals(listOf("Abspielen", "Zufällige Wiedergabe", "track-0", "track-1", "track-2"), first.map { it.mediaMetadata.title.toString() })
        val trackId = first[2].mediaId
        assertEquals(LibraryResult.RESULT_SUCCESS, browser.onGetItem(session, controller, trackId).get().resultCode)
        assertEquals(LibraryResult.RESULT_ERROR_BAD_VALUE, browser.onGetItem(session, controller, "${trackId.substringBeforeLast(':')}:50").get().resultCode)
        val repeated = checkNotNull(browser.onGetChildren(session, controller, "favorites:tracks", 0, 5, null).get(5, TimeUnit.SECONDS).value)
        assertEquals(first.map { it.mediaId }, repeated.map { it.mediaId })
        first.zip(repeated).forEach { (previous, current) -> assertSame(previous, current) }
        val second = checkNotNull(browser.onGetChildren(session, controller, "favorites:tracks", 1, 5, null).get(5, TimeUnit.SECONDS).value)
        assertEquals((3..7).map { "track-$it" }, second.map { it.mediaMetadata.title.toString() })
        browser.startPlayback(first.first().mediaId).get()
        assertEquals(200, JSONObject(requests.single().arguments).getJSONObject("request").getJSONArray("mediaItems").length())
        browser.startPlayback(first.last().mediaId).get()
        val selection = requests.last()
        assertEquals(PlaybackCommandKind.QueuePlayMedia, selection.kind)
        val request = JSONObject(selection.arguments).getJSONObject("request")
        assertEquals("replace", request.getString("option"))
        assertFalse(request.getBoolean("shuffle"))
        val selectedTracks = request.getJSONArray("mediaItems")
        assertEquals((2..199).map { "track-$it" },
            (0 until selectedTracks.length()).map { selectedTracks.getJSONObject(it).getString("item_id") })
        assertTrue(checkNotNull(browser.onGetChildren(session, controller, "favorites:tracks", Int.MAX_VALUE, Int.MAX_VALUE, null).get(5, TimeUnit.SECONDS).value).isEmpty())
    }

    @Test
    fun failedSearchWithoutCachedValuesReportsAnErrorInsteadOfEmptySuccess() {
        val search = queryFixture.search { _, _ -> error("Offline search") }
        val searchBrowser = MediaLibraryBrowser(RuntimeEnvironment.getApplication(), search = search) {
            Futures.immediateVoidFuture()
        }
        try {
            searchBrowser.onSearch(session, controller, "jazz", null).get(5, TimeUnit.SECONDS)
            val result = searchBrowser.onGetChildren(session, controller, "search:tracks?jazz", 0, 10, null)
                .get(5, TimeUnit.SECONDS)
            assertEquals(LibraryResult.RESULT_ERROR_UNKNOWN, result.resultCode)
            org.robolectric.Shadows.shadowOf(android.os.Looper.getMainLooper()).idle()
        } finally {
            searchBrowser.close()
        }
    }

    @Test
    fun cachedSearchTracksReachMedia3BeforeRefreshAndLaterValuesReplaceThem() {
        val started = CountDownLatch(4)
        val releaseRefresh = CountDownLatch(1)
        val search = queryFixture.search { _, _ ->
            started.countDown()
            check(releaseRefresh.await(5, TimeUnit.SECONDS))
            error("Offline refresh")
        }
        val searchBrowser = MediaLibraryBrowser(RuntimeEnvironment.getApplication(), search = search) {
            Futures.immediateVoidFuture()
        }
        try {
            val canceled = searchBrowser.onGetChildren(session, controller, "search:tracks?jazz", 0, Int.MAX_VALUE, null)
            val pending = searchBrowser.onGetChildren(session, controller, "search:tracks?jazz", 0, Int.MAX_VALUE, null)
            assertTrue(started.await(5, TimeUnit.SECONDS))
            canceled.cancel(false)
            assertFalse("One browser cancellation must not cancel another consumer", pending.isCancelled)
            for (name in listOf("Cached", "Refreshed")) {
                val event = JSONObject().put("type", "catalog_updated")
                    .put("query", JSONObject().put("Search", JSONObject()
                        .put("query", "jazz").put("media_type", "track").put("limit", 50)))
                    .put("value", JSONObject().put("Search", JSONObject()
                        .put("tracks", JSONArray().put(item(name, "track")))))
                searchBrowser.onCoreEvent("catalog_updated", catalogEvent = event)
                val result = if (name == "Cached") pending else searchBrowser.onGetChildren(
                    session, controller, "search:tracks?jazz", 0, Int.MAX_VALUE, null)
                assertEquals(listOf("Abspielen", "Zufällige Wiedergabe", name),
                    checkNotNull(result.get(5, TimeUnit.SECONDS).value).map { it.mediaMetadata.title.toString() })
            }
            val page = searchBrowser.onGetChildren(session, controller, "search:tracks?jazz", 1, 2, null)
            assertEquals(listOf("Refreshed"), checkNotNull(page.get(5, TimeUnit.SECONDS).value)
                .map { it.mediaMetadata.title.toString() })
        } finally {
            releaseRefresh.countDown()
            searchBrowser.close()
        }
    }

    @Test
    fun allRecommendationSubmenusWaitForTheirDataAndFinishOnCoreEvents() {
        for ((parent, folderId, mediaType) in listOf(
            Triple("home:artistRecommendations", "user_artist_recommendations", "artist"),
            Triple("home:topAlbums", "user_top_albums_monthly", "album"),
            Triple("home:albumRecommendations", "user_album_recommendations", "album"),
            Triple("home:rediscovery", "user_rediscovery_tracks", "track"),
            Triple("home:recommendations", "user_recommendations", "track"),
            Triple("home:favoriteGenres", "user_genre_playlists_monthly", "playlist"),
            Triple("home:playlistSuggestions", "user_artist_playlists_monthly", "playlist"),
            Triple("home:topTracks", "user_top_tracks_monthly", "track"),
            Triple("home:topArtists", "user_top_artists_monthly", "artist"),
            Triple("discover:artistRadio", "global_artist_radio_playlists", "playlist"),
            Triple("discover:seasonal", "global_seasonal_playlists", "playlist"),
            Triple("discover:globalTracks", "global_top_tracks", "track"),
            Triple("discover:globalArtists", "global_top_artists", "artist"),
            Triple("discover:moods", "global_mood_playlists", "playlist"),
            Triple("discover:genres", "global_genre_playlists", "playlist"),
            Triple("discover:decades", "global_decade_playlists", "playlist"),
            Triple("discover:globalAlbums", "global_popular_artist_albums", "album"),
        )) {
            isLoadingRecommendations = true
            val pending = browser.onGetChildren(session, controller, parent, 0, Int.MAX_VALUE, null)
            assertThrows(TimeoutException::class.java) { pending.get(100, TimeUnit.MILLISECONDS) }
            folders.put(folder(folderId, item(parent, mediaType)))
            publishRecommendations()
            val result = pending.get(5, TimeUnit.SECONDS)
            assertEquals(LibraryResult.RESULT_SUCCESS, result.resultCode)
            assertEquals(parent, checkNotNull(result.value).last().mediaMetadata.title)
        }
    }

    @Test
    fun partialRecommendationFoldersShowAvailableItemsAndCompletedEmptyFoldersDoNotWait() {
        isLoadingRecommendations = true
        val loadingFolder = folder("user_recommendations", item("partial", "track")).put("is_loading", true)
        folders.put(loadingFolder)
        val pending = browser.onGetChildren(session, controller, "home:recommendations", 0, Int.MAX_VALUE, null)
        assertEquals("partial", checkNotNull(pending.get(5, TimeUnit.SECONDS).value).last().mediaMetadata.title)
        loadingFolder.put("is_loading", false)
        publishRecommendations()
        assertEquals("partial", checkNotNull(pending.get(5, TimeUnit.SECONDS).value).last().mediaMetadata.title)

        folders.put(folder("global_popular_artist_albums"))
        publishRecommendations()
        assertTrue(children("discover:globalAlbums").isEmpty())
    }

    @Test
    fun favoriteSubmenusWaitWithoutHidingTheirCategories() {
        userData = JSONObject().put("is_loading_favorites", true)
        val categories = listOf("tracks" to "track", "albums" to "album", "playlists" to "playlist", "artists" to "artist")
        val pending = categories.map { (category, _) ->
            browser.onGetChildren(session, controller, "favorites:$category", 0, Int.MAX_VALUE, null)
        }
        pending.forEach { result ->
            assertThrows(TimeoutException::class.java) { result.get(100, TimeUnit.MILLISECONDS) }
        }
        assertEquals(categories.map { "favorites:${it.first}" }, children("node:favorites").map { it.mediaId })
        assertEquals(listOf("Lieder", "Alben", "Playlists", "Künstler:innen"),
            children("node:favorites").map { it.mediaMetadata.title.toString() })
        val favorites = JSONObject()
        categories.forEach { (category, mediaType) -> favorites.put(category, JSONArray().put(item(category, mediaType))) }
        userData = JSONObject().put("is_loading_favorites", false).put("favorites", favorites)
        browser.onCoreEvent("user_data_favorites_changed")
        pending.zip(categories).forEach { (result, category) ->
            assertEquals(category.first, checkNotNull(result.get(5, TimeUnit.SECONDS).value).last().mediaMetadata.title)
        }
    }

    @Test
    fun playlistsUseCachedPrivateSnapshotDuringRefreshAndKeepFavoritesSeparate() {
        val own = JSONArray().put(item("private", "playlist").put("provider", "library"))
        val favorites = JSONObject().put("playlists", JSONArray().put(item("favorite", "playlist")))
        userData = JSONObject().put("is_loading_playlists", true).put("playlists", own).put("favorites", favorites)
        assertEquals(listOf("private"), children("node:playlists").map { it.mediaMetadata.title.toString() })
        assertEquals(listOf("favorite"), children("favorites:playlists").map { it.mediaMetadata.title.toString() })

        val updated = JSONArray().put(own.getJSONObject(0)).put(item("new", "playlist").put("provider", "library"))
        userData = JSONObject().put("playlists", updated).put("favorites", favorites)
        browser.onCoreEvent("user_data_metadata_changed")
        assertEquals(listOf("private", "new"), children("node:playlists").map { it.mediaMetadata.title.toString() })
        val secondPage = browser.onGetChildren(session, controller, "node:playlists", 1, 1, null)
        assertEquals("new", checkNotNull(secondPage.get(5, TimeUnit.SECONDS).value).single().mediaMetadata.title)
    }

    @Test
    fun sharedCatalogRefreshReachesBothSessionTokensUntilDisconnect() {
        val phone = MediaLibrarySession.Builder(RuntimeEnvironment.getApplication(), player, browser).setId("phone").build()
        val phoneController = MediaSession.ControllerInfo.createTestOnlyControllerInfo(
            "com.android.systemui", 2, 1001, 1, 1, true, Bundle.EMPTY, true)
        try {
            children("node:playlists")
            browser.onSubscribe(phone, phoneController, "node:playlists", null).get()
            browser.onCoreEvent("cache_cleared")
            assertEquals(setOf(session, phone), notifiedSessions.toSet())
            assertEquals(2, notifiedSessions.size)
            notifiedSessions.clear()
            browser.onLegacyBrowserUnbound(session)
            browser.onCoreEvent("cache_cleared")
            assertEquals(listOf(phone), notifiedSessions)
            notifiedSessions.clear()
            browser.onDisconnected(phone, phoneController)
            browser.onCoreEvent("cache_cleared")
            assertTrue(notifiedSessions.isEmpty())
        } finally {
            phone.release()
        }
    }

    @Test
    fun playlistOverviewIgnoresTrackProgressAndCombinesMetadataChanges() {
        val playlist = item("private", "playlist").put("is_loading_tracks", true)
        userData = JSONObject().put("playlists", JSONArray().put(playlist))
        val original = children("node:playlists").single()
        playlist.put("is_loading_tracks", false).put("items", JSONArray().put(item("song", "track")))
        browser.onCoreEvent("user_data_changed")
        assertSame(original, children("node:playlists").single())
        val main = org.robolectric.Shadows.shadowOf(android.os.Looper.getMainLooper())
        main.idle()
        assertTrue(contentChanges.isEmpty())
        for (name in listOf("First", "Final", "Final")) {
            playlist.put("name", name)
            browser.onCoreEvent("user_data_metadata_changed")
            assertEquals(name, children("node:playlists").single().mediaMetadata.title)
        }
        main.idle()
        assertEquals(listOf("node:playlists" to 1), contentChanges)
    }

    @Test
    fun privatePlaylistsExposeMetadataAndReadTracksThroughTheSharedCatalog() {
        userData = JSONObject().put("is_loading_playlists", true)
        val metadata = browser.onGetChildren(session, controller, "node:playlists", 0, Int.MAX_VALUE, null)
        assertThrows(TimeoutException::class.java) { metadata.get(100, TimeUnit.MILLISECONDS) }
        browser.onCoreEvent("provider_instances_changed")
        assertThrows(TimeoutException::class.java) { metadata.get(100, TimeUnit.MILLISECONDS) }

        val playlist = item("private", "playlist").put("provider", "library").put("is_loading_tracks", true)
        userData = JSONObject().put("is_loading_playlists", true).put("playlists", JSONArray().put(playlist))
        browser.onCoreEvent("user_data_metadata_changed")
        val mediaId = checkNotNull(metadata.get(5, TimeUnit.SECONDS).value).single().mediaId
        results["playlistTracks:private"] = JSONArray().put(item("private-track", "track"))
        val tracks = browser.onGetChildren(session, controller, mediaId, 0, Int.MAX_VALUE, null)
        assertEquals(listOf("Abspielen", "Zufällige Wiedergabe", "private-track"),
            checkNotNull(tracks.get(5, TimeUnit.SECONDS).value).map { it.mediaMetadata.title.toString() })
        assertEquals("playlistTracks", references.single().first)
        assertEquals("library", references.single().second.getString("provider"))
    }

    @Test
    fun privatePlaylistMissReportsFailureAndExplicitReopenStartsOneRetry() {
        val started = java.util.concurrent.LinkedBlockingQueue<com.google.common.util.concurrent.SettableFuture<String>>()
        val snapshot = JSONObject().put("playlists", JSONArray().put(
            item("private", "playlist").put("provider", "library").put("is_loading_tracks", true)))
        val scoped = MediaLibraryBrowser(RuntimeEnvironment.getApplication(), query = { _, _ -> snapshot.toString() },
            catalogQuery = { command, _ ->
                assertEquals("playlistTracks", command)
                com.google.common.util.concurrent.SettableFuture.create<String>().also(started::add)
            }) { Futures.immediateVoidFuture() }
        try {
            val parent = checkNotNull(scoped.onGetChildren(session, controller, "node:playlists", 0, 10, null)
                .get(5, TimeUnit.SECONDS).value).single().mediaId
            val failed = scoped.onGetChildren(session, controller, parent, 0, 10, null)
            checkNotNull(started.poll(5, TimeUnit.SECONDS)).setException(IllegalStateException("offline"))
            assertEquals(LibraryResult.RESULT_ERROR_UNKNOWN, failed.get(5, TimeUnit.SECONDS).resultCode)
            val retry = scoped.onGetChildren(session, controller, parent, 0, 10, null)
            val remote = checkNotNull(started.poll(5, TimeUnit.SECONDS))
            assertFalse(retry.isDone)
            remote.set(JSONArray().put(item("online-track", "track")).toString())
            assertEquals("online-track", checkNotNull(retry.get(5, TimeUnit.SECONDS).value).last().mediaMetadata.title)
            assertTrue(started.isEmpty())
        } finally { scoped.close() }
    }

    @Test
    fun finishedEmptyFavoritesDoNotRemainLoading() {
        userData = JSONObject().put("is_loading_favorites", true)
        val pending = browser.onGetChildren(session, controller, "favorites:tracks", 0, Int.MAX_VALUE, null)
        assertThrows(TimeoutException::class.java) { pending.get(100, TimeUnit.MILLISECONDS) }
        userData = JSONObject().put("is_loading_favorites", false)
        browser.onCoreEvent("user_data_metadata_changed")
        assertTrue(checkNotNull(pending.get(5, TimeUnit.SECONDS).value).isEmpty())
    }

    @Test
    fun closingBrowserCancelsUnfinishedLoadingRequests() {
        isLoadingRecommendations = true
        val pending = browser.onGetChildren(session, controller, "discover:globalTracks", 0, Int.MAX_VALUE, null)
        assertThrows(TimeoutException::class.java) { pending.get(100, TimeUnit.MILLISECONDS) }
        browser.close()
        assertTrue(pending.isCancelled)
    }

    @Test
    fun staticMenusRemainImmediateWhileDataQueryIsBlocked() {
        val queryStarted = CountDownLatch(1)
        val remote = com.google.common.util.concurrent.SettableFuture.create<String>()
        val blockedBrowser = MediaLibraryBrowser(RuntimeEnvironment.getApplication(), catalogQuery = { _, _ ->
            queryStarted.countDown()
            remote
        }) { Futures.immediateVoidFuture() }
        try {
            val pending = blockedBrowser.onGetChildren(session, controller, "home:recent", 0, Int.MAX_VALUE, null)
            assertTrue(queryStarted.await(5, TimeUnit.SECONDS))
            for ((parent, expected) in listOf(
                "root" to listOf("node:home", "node:discover", "node:playlists", "node:favorites"),
                "node:home" to listOf("home:recommendations", "home:favoriteGenres", "home:playlistSuggestions",
                    "home:topTracks", "home:topArtists", "home:artistRecommendations", "home:topAlbums",
                    "home:albumRecommendations", "home:rediscovery", "home:recent"),
                "node:discover" to listOf("discover:artistRadio", "discover:seasonal", "discover:globalTracks", "discover:globalArtists",
                    "discover:moods", "discover:genres", "discover:decades", "discover:globalAlbums"),
                "node:favorites" to listOf("favorites:tracks", "favorites:albums", "favorites:playlists", "favorites:artists"),
            )) {
                val result = blockedBrowser.onGetChildren(session, controller, parent, 0, Int.MAX_VALUE, null)
                assertTrue("$parent must not wait for data queries", result.isDone)
                assertEquals(expected, checkNotNull(result.get().value).map { it.mediaId })
            }
            remote.set("[]")
            pending.get(5, TimeUnit.SECONDS)
        } finally {
            blockedBrowser.close()
        }
    }

    @Test
    fun homeListsRecommendationSectionsWithGridStylesForBrowsableCollections() {
        val sections = children("node:home")
        assertEquals(listOf("Lied-Empfehlungen", "Lieblingsgenres", "Playlist-Empfehlungen",
            "Lieblingslieder", "Lieblingskünstler:innen", "Künstler:innen-Empfehlungen", "Top-Alben",
            "Album-Empfehlungen", "Lange nicht gehört", "Kürzlich gespielt"),
            sections.map { it.mediaMetadata.title.toString() })
        assertTrue(sections.all { it.mediaMetadata.isBrowsable == true && it.mediaMetadata.isPlayable == false })
        val gridSections = setOf("home:favoriteGenres", "home:playlistSuggestions", "home:topArtists",
            "home:artistRecommendations", "home:topAlbums", "home:albumRecommendations")
        sections.forEach { section ->
            assertEquals(section.mediaId, section.mediaId in gridSections,
                section.mediaMetadata.extras?.getInt(MediaConstants.EXTRAS_KEY_CONTENT_STYLE_BROWSABLE) ==
                    MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM)
        }
        assertTrue(recommendationViews.isEmpty())
    }

    @Test
    fun homeArtistRecommendationsAndRediscoveryExposeTheirMediaAndPlayback() {
        folders.put(folder("user_artist_recommendations", item("recommended-artist", "artist")))
        folders.put(folder("user_rediscovery_tracks", item("rediscovered-track", "track")))
        val artist = children("home:artistRecommendations").single()
        assertEquals("recommended-artist", artist.mediaMetadata.title)
        assertEquals(true, artist.mediaMetadata.isBrowsable)
        assertEquals(false, artist.mediaMetadata.isPlayable)
        assertEquals(listOf("Artist-Radio", "Alben", "Ähnliche Artists", "Top-Tracks"),
            children(artist.mediaId).map { it.mediaMetadata.title.toString() })
        val tracks = children("home:rediscovery")
        assertEquals(listOf("Abspielen", "Zufällige Wiedergabe", "rediscovered-track"),
            tracks.map { it.mediaMetadata.title.toString() })
        assertEquals(true, tracks.last().mediaMetadata.isPlayable)
        browser.startPlayback(tracks.first().mediaId).get(5, TimeUnit.SECONDS)
        val request = JSONObject(requests.single().arguments).getJSONObject("request")
        assertEquals("replace", request.getString("option"))
        val mediaItems = request.getJSONArray("mediaItems")
        assertEquals(1, mediaItems.length())
        assertEquals("rediscovered-track", mediaItems.getJSONObject(0).getString("item_id"))
    }

    @Test
    fun discoverListsRequestedSectionsWithMatchingIconsAndGridStyles() {
        val sections = children("node:discover")
        assertEquals(listOf("Das hören andere", "Was jetzt passt", "Track-Charts weltweit", "Künstler:innen-Charts",
            "Musik für deine Stimmung", "Genres entdecken", "Dekadenmixe",
            "Album-Empfehlungen"), sections.map { it.mediaMetadata.title.toString() })
        assertTrue(sections.all { it.mediaMetadata.isBrowsable == true && it.mediaMetadata.isPlayable == false })
        val icons = listOf("groups", "calendar_month", "music_note", "artist", "sentiment_satisfied",
            "genres", "history_2", "album")
        sections.take(icons.size).zip(icons).forEach { (section, icon) ->
            assertEquals("android.resource://com.joie96.mashin/drawable/$icon",
                section.mediaMetadata.artworkUri.toString())
        }
        sections.forEach { section ->
            assertEquals(section.mediaId, section.mediaId != "discover:globalTracks",
                section.mediaMetadata.extras?.getInt(MediaConstants.EXTRAS_KEY_CONTENT_STYLE_BROWSABLE) ==
                    MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM)
        }
        assertTrue(references.isEmpty())
    }

    @Test
    fun discoverPlaylistGridsAndTrackChartsExposeOnlyTheirCorrespondingMedia() {
        for ((parent, folderId) in listOf(
            "discover:artistRadio" to "global_artist_radio_playlists",
            "discover:seasonal" to "global_seasonal_playlists",
            "discover:genres" to "global_genre_playlists",
            "discover:decades" to "global_decade_playlists",
        )) {
            folders.put(folder(folderId, item(parent, "playlist"), item("wrong", "track")))
            publishRecommendations()
            val playlist = children(parent).single()
            assertEquals(parent, playlist.mediaMetadata.title)
            assertEquals(true, playlist.mediaMetadata.isBrowsable)
            assertEquals(false, playlist.mediaMetadata.isPlayable)
        }
        folders.put(folder("global_top_tracks", item("chart-track", "track"), item("wrong", "artist")))
        publishRecommendations()
        val tracks = children("discover:globalTracks")
        assertEquals(listOf("Abspielen", "Zufällige Wiedergabe", "chart-track"),
            tracks.map { it.mediaMetadata.title.toString() })
        assertEquals(true, tracks.last().mediaMetadata.isPlayable)
    }

    @Test
    fun moodPlaylistsExposeLocalCoverUrisInsteadOfServerArtwork() {
        val playlist = item("global_mood_playlist_focus", "playlist").put("metadata", JSONObject()
            .put("images", JSONArray().put(JSONObject().put("type", "thumb")
                .put("path", "https://example.com/playlist.jpg").put("provider", "test"))))
        folders.put(folder("global_mood_playlists", playlist))
        assertEquals("content://com.joie96.mashin.mediaart/mood/focus",
            children("discover:moods").single().mediaMetadata.artworkUri.toString())
    }

    @Test
    fun recommendationChangeReloadsCompletedViewInsteadOfReusingItsOldSnapshot() {
        folders.put(folder("user_recommendations", item("cached", "track")))
        assertEquals("cached", children("home:recommendations").last().mediaMetadata.title)
        folders.put(0, folder("user_recommendations", item("online", "track")))
        browser.onCoreEvent("recommendations_changed")
        assertEquals("online", children("home:recommendations").last().mediaMetadata.title)
        assertEquals(listOf("home", "home"), recommendationViews)
    }

    @Test
    fun recommendationQueriesSelectTheRequiredView() {
        folders.put(folder("user_recommendations", item("home-track", "track")))
        folders.put(folder("global_top_tracks", item("explore-track", "track")))
        assertEquals("home-track", children("home:recommendations").last().mediaMetadata.title)
        assertEquals("explore-track", children("discover:globalTracks").last().mediaMetadata.title)
        assertEquals(listOf("home", "explore"), recommendationViews)
    }

    @Test
    fun libraryArtistSummaryResolvesProviderBeforeLoadingAlbums() {
        val artist = item("42", "artist").put("provider", "library")
        folders.put(folder("global_top_artists", artist))
        results["artist:42"] = JSONArray().put(JSONObject(artist.toString()).put("provider_mappings",
            JSONArray().put(JSONObject("""{"item_id":"artist-id","provider_instance":"streaming"}"""))))
        results["artistAlbums:artist-id"] = JSONArray().put(item("album", "album"))
        val sections = children(children("discover:globalArtists").single().mediaId)
        repeat(2) { assertEquals("album", children(sections[1].mediaId).single().mediaMetadata.title) }
        assertEquals(listOf("artist", "artistAlbums"), references.map { it.first })
        assertEquals("streaming", references.last().second.getString("provider"))
    }

    @Test
    fun artistAlbumGridUsesThePreferredAvailableServiceInsteadOfLibraryIds() {
        val mappings = JSONArray().put(JSONObject("""{"item_id":"other","provider_instance":"other"}"""))
            .put(JSONObject("""{"item_id":"mapped","provider_instance":"preferred","provider_domain":"service"}"""))
        val artist = item("42", "artist").put("provider", "library").put("provider_mappings", mappings)
        folders.put(folder("global_top_artists", artist))
        results["artistAlbums:mapped"] = JSONArray().put(item("album", "album"))
        val sections = children(children("discover:globalArtists").single().mediaId)
        for (section in sections.slice(1..2)) {
            assertEquals(MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM,
                section.mediaMetadata.extras?.getInt(MediaConstants.EXTRAS_KEY_CONTENT_STYLE_BROWSABLE))
        }
        assertEquals("album", children(sections[1].mediaId).single().mediaMetadata.title)
        assertEquals("preferred", references.last().second.getString("provider"))
    }

    @Test
    fun hostsWithoutInlineActionsOpenTheTrackMenuDirectlyAndCanPlayFromTheSelectedRow() {
        userData = JSONObject().put("favorites", JSONObject().put("tracks",
            JSONArray().put(item("first", "track")).put(item("second", "track")).put(item("third", "track"))))
        val callback = PlaybackSessionCallback("com.joie96.mashin", browser) { error("Unexpected session command") }
        fun browse(id: String) = checkNotNull(callback.onGetChildren(session, controller, id, 0, 100, null)
            .get(5, TimeUnit.SECONDS).value)
        val rows = browse("favorites:tracks")
        assertEquals(listOf("Abspielen", "Zufällige Wiedergabe", "first", "second", "third"),
            rows.map { it.mediaMetadata.title })
        assertTrue(rows.take(2).all { it.mediaMetadata.isPlayable == true })
        assertTrue(rows.drop(2).all { it.mediaMetadata.isBrowsable == true &&
            it.mediaMetadata.isPlayable == false && it.mediaMetadata.supportedCommands.isEmpty() })
        val selected = rows[3]
        callback.onUnsubscribe(session, controller, "favorites:tracks").get()
        assertEquals(selected, callback.onGetItem(session, controller, selected.mediaId).get().value)
        val actions = browse(selected.mediaId)
        assertTrue(requests.isEmpty())
        assertEquals(listOf("Ab hier Abspielen", "Abspielen", "Radio starten", "Als Nächstes spielen",
            "Als Letztes spielen", "Favorit entfernen"), actions.map { it.mediaMetadata.title })
        assertTrue(actions.all { it.mediaMetadata.isPlayable == true && it.mediaMetadata.isBrowsable == false })
        browser.startPlayback(actions[0].mediaId).get()
        val fromHere = JSONObject(requests.single().arguments).getJSONObject("request")
        assertEquals("replace", fromHere.getString("option"))
        assertFalse(fromHere.getBoolean("shuffle"))
        val items = fromHere.getJSONArray("mediaItems")
        assertEquals(listOf("second", "third"), (0 until items.length()).map { items.getJSONObject(it).getString("item_id") })
        browser.startPlayback(actions[1].mediaId).get()
        val single = JSONObject(requests.last().arguments).getJSONObject("request").getJSONArray("mediaItems")
        assertEquals(1, single.length())
        assertEquals("second", single.getJSONObject(0).getString("item_id"))
        browser.startPlayback(actions[2].mediaId).get()
        assertEquals(PlaybackCommandKind.StartRadio, requests.last().kind)
        assertEquals("second", JSONObject(requests.last().arguments).getJSONArray("mediaItems").getJSONObject(0).getString("item_id"))
        browser.onDisconnected(session, controller)
        assertEquals(LibraryResult.RESULT_ERROR_BAD_VALUE, callback.onGetItem(session, controller, selected.mediaId).get().resultCode)
    }

    @Test
    fun popularAlbumsAndChartArtistsExposeTheirNestedContentsAndPlayback() {
        folders.put(folder("global_popular_artist_albums", item("album", "album"), item("wrong", "artist")))
        folders.put(folder("global_top_artists", item("artist", "artist")))
        results["albumTracks:album"] = JSONArray().put(item("album-track", "track"))
        results["artistAlbums:artist"] = JSONArray().put(item("album", "album"))
        results["artistTopTracks:artist"] = JSONArray().put(item("artist-track", "track"))
        results["similarArtists:artist"] = JSONArray().put(item("similar", "artist"))
        val album = children("discover:globalAlbums").single()
        assertTrue(album.mediaMetadata.isBrowsable == true)
        val tracks = children(album.mediaId)
        assertEquals("album-track", tracks.last().mediaMetadata.title)
        browser.startPlayback(tracks.first().mediaId).get()
        assertEquals(PlaybackCommandKind.QueuePlayMedia, requests.last().kind)

        val artist = children("discover:globalArtists").single()
        val artistSections = children(artist.mediaId)
        assertEquals(listOf("Artist-Radio", "Alben", "Ähnliche Artists", "Top-Tracks"),
            artistSections.map { it.mediaMetadata.title.toString() })
        browser.startPlayback(artistSections[0].mediaId).get()
        assertEquals(PlaybackCommandKind.StartRadio, requests.last().kind)
        assertEquals(album.mediaId, children(artistSections[1].mediaId).single().mediaId)
        assertEquals("similar", children(artistSections[2].mediaId).single().mediaMetadata.title)
        assertEquals("artist-track", children(artistSections[3].mediaId).last().mediaMetadata.title)
    }

    @Test
    fun chartSongsFilterInvalidEntriesAndRadioFoldersExposePlaylists() {
        assertTrue(children("discover:globalTracks").isEmpty())
        folders.put(folder("global_top_tracks", item("song", "track"), item("wrong", "album"),
            item("", "track"), item("missing-provider", "track").put("provider", "")))
        publishRecommendations()
        val songs = children("discover:globalTracks")
        assertEquals(listOf("Abspielen", "Zufällige Wiedergabe", "song"),
            songs.map { it.mediaMetadata.title.toString() })
        assertTrue(children("discover:artistRadio").isEmpty())
        folders.put(folder("global_artist_radio_playlists", item("radio-playlist", "playlist")))
        publishRecommendations()
        assertEquals("radio-playlist", children("discover:artistRadio").single().mediaMetadata.title)
    }

    // Fixtures cross the same JSON boundary as Rust query results.
    private fun publishRecommendations() {
        listOf("home", "explore").forEach { view ->
            browser.onCoreEvent("recommendations_updated", catalogEvent = JSONObject()
                .put("type", "recommendations_updated").put("view", view)
                .put("snapshot", JSONObject().put("folders", folders).put("is_loading", isLoadingRecommendations)))
        }
    }

    @Test
    fun nativeRecentReadPublishesBeforeCompletionAndLastControllerDisconnectCancelsIt() {
        val started = CountDownLatch(1)
        val nativeIds = mutableListOf<Long>()
        val canceledIds = mutableListOf<Long>()
        val nativeRequests = com.joie96.mashin.core.NativeQueryRequests({ id, kind, _ ->
            assertEquals("recentlyPlayedTracks", kind)
            nativeIds.add(id); started.countDown(); true
        }, { id -> canceledIds.add(id); true })
        val recentBrowser = MediaLibraryBrowser(RuntimeEnvironment.getApplication(), queryRequests = nativeRequests) {
            Futures.immediateVoidFuture()
        }
        val other = MediaSession.ControllerInfo.createTestOnlyControllerInfo(
            "other", 2, 1001, 0, 0, true, Bundle.EMPTY, true)
        try {
            val first = recentBrowser.onGetChildren(session, controller, "home:recent", 0, 10, null)
            assertTrue(started.await(5, TimeUnit.SECONDS))
            val second = recentBrowser.onGetChildren(session, other, "home:recent", 1, 2, null)
            first.cancel(false)
            assertTrue(canceledIds.isEmpty())
            val event = JSONObject().put("type", "catalog_updated")
                .put("query", JSONObject().put("RecentlyPlayed", JSONObject().put("limit", 50)))
                .put("value", JSONObject().put("Tracks", JSONArray().put(item("cached", "track").apply { remove("media_type") })))
            recentBrowser.onCoreEvent("catalog_updated", catalogEvent = event)
            assertEquals(listOf("cached"), checkNotNull(second.get(5, TimeUnit.SECONDS).value)
                .map { it.mediaMetadata.title.toString() })
            assertTrue(canceledIds.isEmpty())
            recentBrowser.onDisconnected(session, controller)
            assertTrue(canceledIds.isEmpty())
            recentBrowser.onDisconnected(session, other)
            assertEquals(nativeIds, canceledIds)
            recentBrowser.onCoreEvent("catalog_updated", catalogEvent = event)
        } finally { recentBrowser.close() }
    }

    @Test
    fun partialFavoriteAndPrivateTrackSnapshotsAreVisibleWhileTheirRefreshIsLoading() {
        userData = JSONObject().put("is_loading_favorites", true).put("favorites", JSONObject()
            .put("albums", JSONArray().put(item("cached-album", "album"))))
        assertEquals("cached-album", children("favorites:albums").single().mediaMetadata.title)
        val playlist = item("private", "playlist").put("provider", "library").put("is_loading_tracks", true)
            .put("items", JSONArray().put(item("cached-track", "track")))
        userData.put("playlists", JSONArray().put(playlist)).put("is_loading_playlists", true)
        val parent = children("node:playlists").single().mediaId
        results["playlistTracks:private"] = JSONArray().put(item("cached-track", "track"))
        assertEquals("cached-track", children(parent).last().mediaMetadata.title)
        assertEquals("playlistTracks", references.single().first)
    }

    @Test
    fun subscriptionSurvivesCanceledPageUntilUnsubscribeAndSessionChangeRetiresRequests() {
        val started = java.util.concurrent.LinkedBlockingQueue<Long>()
        val canceled = java.util.concurrent.LinkedBlockingQueue<Long>()
        val nativeRequests = com.joie96.mashin.core.NativeQueryRequests({ id, _, _ -> started.add(id); true },
            { id -> canceled.add(id); true })
        val scoped = MediaLibraryBrowser(RuntimeEnvironment.getApplication(), queryRequests = nativeRequests) { Futures.immediateVoidFuture() }
        try {
            scoped.onSubscribe(session, controller, "home:recent", null).get()
            val page = scoped.onGetChildren(session, controller, "home:recent", 0, 10, null)
            val first = checkNotNull(started.poll(5, TimeUnit.SECONDS))
            page.cancel(false)
            assertTrue(canceled.isEmpty())
            scoped.onUnsubscribe(session, controller, "home:recent").get()
            assertEquals(first, canceled.poll(5, TimeUnit.SECONDS))
            val pending = scoped.onGetChildren(session, controller, "home:recent", 0, 10, null)
            val second = checkNotNull(started.poll(5, TimeUnit.SECONDS))
            scoped.onCoreEvent("session_changed")
            assertTrue(pending.isCancelled)
            assertEquals(second, canceled.poll(5, TimeUnit.SECONDS))
            scoped.onCoreEvent("android_query_completed", catalogEvent = JSONObject()
                .put("type", "android_query_completed").put("request_id", second).put("result", JSONArray()))
            assertTrue(pending.isCancelled)
        } finally { scoped.close() }
    }

    @Test
    fun newControllerSearchStartsImmediatelyAndRetainsOtherControllersOldSearch() {
        val started = mutableListOf<Long>()
        val canceled = mutableListOf<Long>()
        val nativeRequests = com.joie96.mashin.core.NativeQueryRequests({ id, _, _ -> started.add(id); true },
            { id -> canceled.add(id); true })
        val scoped = MediaLibraryBrowser(RuntimeEnvironment.getApplication(), queryRequests = nativeRequests) { Futures.immediateVoidFuture() }
        val other = MediaSession.ControllerInfo.createTestOnlyControllerInfo("other", 2, 1001, 0, 0, true, Bundle.EMPTY, true)
        try {
            scoped.onSearch(session, controller, "old", null).get()
            scoped.onSearch(session, other, "old", null).get()
            assertEquals(4, started.size)
            val oldPage = scoped.onGetChildren(session, controller, "search:tracks?old", 0, 10, null)
            scoped.onSearch(session, controller, "new", null).get()
            assertEquals(8, started.size)
            assertTrue(oldPage.isCancelled)
            assertTrue(canceled.isEmpty())
            scoped.onDisconnected(session, other)
            assertEquals(started.take(4).toSet(), canceled.toSet())
        } finally { scoped.close() }
        assertEquals(started.toSet(), canceled.toSet())
    }

    @Test
    fun emptyCatalogCacheWaitsUntilRefreshConfirmsNoItems() {
        val remote = com.google.common.util.concurrent.SettableFuture.create<String>()
        val started = CountDownLatch(1)
        val scoped = MediaLibraryBrowser(RuntimeEnvironment.getApplication(), catalogQuery = { _, _ -> started.countDown(); remote }) {
            Futures.immediateVoidFuture()
        }
        try {
            val pending = scoped.onGetChildren(session, controller, "home:recent", 0, 10, null)
            assertTrue(started.await(5, TimeUnit.SECONDS))
            scoped.onCoreEvent("provider_instances_changed")
            assertFalse(remote.isCancelled)
            val query = JSONObject().put("RecentlyPlayed", JSONObject().put("limit", 50))
            scoped.onCoreEvent("catalog_updated", catalogEvent = JSONObject().put("type", "catalog_updated")
                .put("query", query).put("value", JSONObject().put("Tracks", JSONArray())))
            assertThrows(TimeoutException::class.java) { pending.get(100, TimeUnit.MILLISECONDS) }
            scoped.onCoreEvent("catalog_read_changed", catalogEvent = JSONObject().put("type", "catalog_read_changed")
                .put("query", query).put("snapshot", JSONObject().put("phase", "refreshing").put("is_server_complete", true)))
            assertTrue(checkNotNull(pending.get(5, TimeUnit.SECONDS).value).isEmpty())
            assertFalse(remote.isDone)
        } finally { scoped.close() }
    }

    @Test
    fun failedNativeMissFinishesWaitingBrowserWithErrorNotEmptySuccess() {
        val remote = com.google.common.util.concurrent.SettableFuture.create<String>()
        val started = CountDownLatch(1)
        val scoped = MediaLibraryBrowser(RuntimeEnvironment.getApplication(), catalogQuery = { _, _ -> started.countDown(); remote }) {
            Futures.immediateVoidFuture()
        }
        try {
            val pending = scoped.onGetChildren(session, controller, "home:recent", 0, 10, null)
            assertTrue(started.await(5, TimeUnit.SECONDS))
            remote.setException(IllegalStateException("offline"))
            assertEquals(LibraryResult.RESULT_ERROR_UNKNOWN, pending.get(5, TimeUnit.SECONDS).resultCode)
        } finally { scoped.close() }
    }

    @Test
    fun albumPlaylistAndArtistSectionsDisplayTypedCacheBeforeEveryRemoteCompletion() {
        val started = java.util.concurrent.LinkedBlockingQueue<Pair<String, com.google.common.util.concurrent.SettableFuture<String>>>()
        val snapshot = JSONObject().put("favorites", JSONObject()
            .put("albums", JSONArray().put(item("album", "album")))
            .put("playlists", JSONArray().put(item("playlist", "playlist")))
            .put("artists", JSONArray().put(item("artist", "artist"))))
        val scoped = MediaLibraryBrowser(RuntimeEnvironment.getApplication(), query = { _, _ -> snapshot.toString() },
            catalogQuery = { kind, _ -> com.google.common.util.concurrent.SettableFuture.create<String>().also { started.add(kind to it) } }) {
            Futures.immediateVoidFuture()
        }
        try {
            listOf("albums", "playlists", "artists").forEach { category ->
                scoped.onGetChildren(session, controller, "favorites:$category", 0, 10, null).get(5, TimeUnit.SECONDS)
            }
            for ((parent, kind, id) in listOf(
                Triple("browse:album:test:album", LibraryReadKind.AlbumTracks, "album"),
                Triple("browse:playlist:test:playlist", LibraryReadKind.PlaylistTracks, "playlist"),
                Triple("artistAlbums:browse:artist:test:artist", LibraryReadKind.ArtistAlbums, "artist"),
                Triple("artistTopTracks:browse:artist:test:artist", LibraryReadKind.ArtistTopTracks, "artist"),
                Triple("similarArtists:browse:artist:test:artist", LibraryReadKind.SimilarArtists, "artist"),
            )) {
                val pending = scoped.onGetChildren(session, controller, parent, 0, Int.MAX_VALUE, null)
                val (command, remote) = checkNotNull(started.poll(5, TimeUnit.SECONDS))
                assertEquals(kind.command, command)
                val event = JSONObject().put("type", "catalog_updated")
                    .put("query", JSONObject().put(kind.catalog, JSONObject().put("item_id", id).put("provider", "test").put("limit", 50)))
                    .put("value", JSONObject().put(kind.value, JSONArray().put(item("cached", kind.mediaType).apply { remove("media_type") })))
                scoped.onCoreEvent("catalog_updated", catalogEvent = event)
                assertEquals("cached", checkNotNull(pending.get(5, TimeUnit.SECONDS).value).last().mediaMetadata.title)
                assertFalse(remote.isDone)
                event.put("value", JSONObject().put(kind.value, JSONArray()))
                scoped.onCoreEvent("catalog_updated", catalogEvent = event)
                remote.setException(IllegalStateException("offline"))
                assertTrue(checkNotNull(scoped.onGetChildren(session, controller, parent, 0, 10, null)
                    .get(5, TimeUnit.SECONDS).value).isEmpty())
                val (retryCommand, retry) = checkNotNull(started.poll(5, TimeUnit.SECONDS))
                assertEquals(kind.command, retryCommand)
                assertFalse(retry.isDone)
            }
        } finally { scoped.close() }
    }

    // Legacy Auto sends only the ID before Media3 sets the item, prepares and plays it.
    private fun assertAutoPlaybackSelection(
        callback: PlaybackSessionCallback,
        selection: MediaItem,
        kind: PlaybackCommandKind,
        expectedTitle: CharSequence? = selection.mediaMetadata.title,
        expectedArtwork: android.net.Uri? = selection.mediaMetadata.artworkUri,
    ) {
        val completion = SettableFuture.create<Void?>()
        playbackCompletion = completion
        val transportController = MediaSession.ControllerInfo.createTestOnlyControllerInfo(
            controller.packageName, 2, 1000, 0, 0, true, Bundle.EMPTY, true)
        val resolved = callback.onSetMediaItems(session, transportController,
            listOf(MediaItem.Builder().setMediaId(selection.mediaId).build()), C.INDEX_UNSET, C.TIME_UNSET).get()
        player.setMediaItems(resolved.mediaItems, true)
        player.prepare()
        player.play()
        assertEquals(kind, requests.single().kind)
        assertTrue(requests.single().canStartPlayback)
        assertEquals(Player.STATE_BUFFERING, player.playbackState)
        assertTrue(player.playWhenReady)
        assertEquals(selection.mediaId, player.currentMediaItem?.mediaId)
        assertEquals(expectedTitle, player.mediaMetadata.title)
        assertEquals(expectedArtwork, player.mediaMetadata.artworkUri)

        val playing = resolved.mediaItems.single().buildUpon().setMediaId("queue-track").build()
        player.updateState(PlaybackSnapshot.empty().copy(status = PlaybackStatus.Playing, mediaItems = listOf(playing)))
        completion.set(null)
        org.robolectric.Shadows.shadowOf(Looper.getMainLooper()).idle()
        assertEquals("queue-track", player.currentMediaItem?.mediaId)
        assertTrue(player.isPlaying)
        player.updateState(PlaybackSnapshot.empty())
    }

    private fun children(parentId: String): List<MediaItem> {
        val result = browser.onGetChildren(session, controller, parentId, 0, Int.MAX_VALUE, null)
            .get(5, TimeUnit.SECONDS)
        assertEquals(LibraryResult.RESULT_SUCCESS, result.resultCode)
        return checkNotNull(result.value)
    }

    private fun item(itemId: String, mediaType: String): JSONObject = JSONObject()
        .put("item_id", itemId).put("media_type", mediaType).put("provider", "test").put("name", itemId)

    private fun folder(folderId: String, vararg items: JSONObject): JSONObject = JSONObject()
        .put("item_id", folderId).put("items", JSONArray(items.toList()))
}
