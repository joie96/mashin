package com.joie96.mashin.media

import android.app.NotificationManager
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.service.media.MediaBrowserService
import android.util.Log
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.DefaultMediaNotificationProvider
import androidx.media3.session.MediaLibraryService
import androidx.media3.session.MediaSession
import androidx.media3.session.SessionResult
import com.joie96.mashin.core.RustCoreBridge
import com.joie96.mashin.media.artwork.MediaArtworkContentProvider
import com.joie96.mashin.media.library.MediaLibraryBrowser
import com.joie96.mashin.media.notification.PlaybackNotificationProvider
import com.joie96.mashin.media.session.PlaybackCommandKind
import com.joie96.mashin.media.session.PlaybackRequest
import com.joie96.mashin.media.session.PlaybackSessionCallback
import com.joie96.mashin.media.session.PlaybackSessionActions
import com.joie96.mashin.media.session.PlaybackSessionCommands
import com.joie96.mashin.media.session.PlaybackSessions
import com.joie96.mashin.media.session.PlaybackSnapshot
import com.joie96.mashin.media.session.PlaybackSnapshotMapper
import com.joie96.mashin.media.session.PlaybackSnapshotRefresh
import com.joie96.mashin.media.session.RustSessionPlayer
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import com.google.common.util.concurrent.MoreExecutors
import com.google.common.util.concurrent.SettableFuture
import java.util.concurrent.Executors
import org.json.JSONObject

/** Owns Android playback independently of Flutter. Rust remains the sole queue/state owner. */
@UnstableApi
class PlaybackService : MediaLibraryService() {
    companion object {
        private const val TAG = "MashinPlaybackService"
        // Process-scoped serialization prevents an old service shutdown racing a new restore.
        private val coreExecutor = Executors.newSingleThreadExecutor()
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var sessionPlayer: RustSessionPlayer? = null
    private var playbackSessions: PlaybackSessions? = null
    private var browser: MediaLibraryBrowser? = null
    private lateinit var notificationProvider: PlaybackNotificationProvider
    private lateinit var audioFocus: PlaybackAudioFocus
    private lateinit var androidAutoConnection: AndroidAutoConnection
    private var coreSnapshot = PlaybackSnapshot.empty()
    private var snapshot = coreSnapshot
    private var artworkRevision = 0L
    @Volatile private var isDestroyed = false
    private var hasRestoredSession = false
    private var pendingPlaybackStarts = 0
    private var notificationUpdateGeneration = 0L
    private val snapshotRefresh = PlaybackSnapshotRefresh(::scheduleSnapshotRead, ::applySnapshot)
    @Volatile private var isCoreReady = false
    private var isProcessingCommand = false
    private var isProcessingPlaybackStart = false
    private var executingRequest: PlaybackRequest? = null
    private var initializationError: String? = null
    private data class PendingCommand(val request: PlaybackRequest, val completion: SettableFuture<SessionResult>)
    private val pendingCommands = ArrayDeque<PendingCommand>()
    private val wakeLock by lazy {
        getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "mashin:playback")
            .apply { setReferenceCounted(false) }
    }

    // Service lifecycle and native session ownership.
    override fun onCreate() {
        super.onCreate()
        Log.d(TAG, "Creating playback service")
        notificationProvider = PlaybackNotificationProvider(this)
        setMediaNotificationProvider(notificationProvider)
        audioFocus = PlaybackAudioFocus(this, ::pauseLocalPlayback)
        RustCoreBridge.initializeCore(applicationContext)
        val initializedBrowser = MediaLibraryBrowser(applicationContext, query = { kind, argument ->
            if (kind == "getUserData" && !isCoreReady) null else RustCoreBridge.query(kind, argument)
        }, dispatchCommand = ::dispatchPlayerCommand)
        browser = initializedBrowser
        val player = RustSessionPlayer(::dispatchPlayerCommand, initializedBrowser::startPlayback, initializedBrowser::resolveLibraryMediaItem)
        sessionPlayer = player
        val callback = PlaybackSessionCallback(packageName, initializedBrowser, readSnapshot = { snapshot }, dispatchCommand = ::dispatchCoreCommand)
        playbackSessions = PlaybackSessions(this, player, initializedBrowser.trackMenuButton, notificationProvider.sessionActivity, callback)
        PlaybackSessionLifecycle.shared.attachSession { stopSelf() }
        androidAutoConnection = AndroidAutoConnection(this, ::pauseLocalPlayback)
        setListener(object : androidx.media3.session.MediaSessionService.Listener {
            override fun onForegroundServiceStartNotAllowedException() {
                Log.e(TAG, "Foreground playback was rejected by Android")
                dispatchCoreCommand(PlaybackRequest(PlaybackCommandKind.TransportPause))
            }
        })
        RustCoreBridge.observeEvents(::applyCoreEvent)
        coreExecutor.execute {
            try {
                hasRestoredSession = RustCoreBridge.restorePersistedSession()
                val restoredSnapshot = readSnapshot()
                mainHandler.post {
                    if (!isDestroyed) {
                        applySnapshot(restoredSnapshot)
                        isCoreReady = true
                        initializedBrowser.onUserDataAvailable()
                        executeNextCommand()
                    }
                }
            } catch (error: Exception) {
                Log.e(TAG, "Native session restore failed", error)
                mainHandler.post {
                    if (!isDestroyed) {
                        initializationError = error.message ?: "Native session restore failed"
                        isCoreReady = true
                        initializedBrowser.onUserDataAvailable()
                        executeNextCommand()
                    }
                }
            }
        }
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaLibrarySession? =
        if (isDestroyed) null else playbackSessions?.sessionFor(controllerInfo)

    override fun onUnbind(intent: Intent): Boolean {
        if (intent.action == MediaBrowserService.SERVICE_INTERFACE) playbackSessions?.onLegacyBrowserUnbound()
        return super.onUnbind(intent)
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        PlaybackSessionLifecycle.shared.removeActivityTask()
    }

    override fun onDestroy() {
        releaseSession()
        super.onDestroy()
    }

    // Session and native resources belong to the service, not individual controller connections.
    private fun releaseSession() {
        if (isDestroyed) return
        isDestroyed = true
        PlaybackSessionLifecycle.shared.detachSession()
        Log.d(TAG, "Shutting down playback session")
        pendingCommands.forEach { it.completion.set(failedResult("Playback service disconnected")) }
        pendingCommands.clear()
        RustCoreBridge.stopObservingEvents()
        androidAutoConnection.close()
        audioFocus.release()
        if (wakeLock.isHeld) wakeLock.release()
        browser?.close()
        browser = null
        playbackSessions?.close()
        playbackSessions = null
        sessionPlayer?.release()
        sessionPlayer = null
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        getSystemService(NotificationManager::class.java).cancel(DefaultMediaNotificationProvider.DEFAULT_NOTIFICATION_ID)
        coreExecutor.execute {
            try {
                RustCoreBridge.command(PlaybackCommandKind.Shutdown.action, "{}")
            } catch (error: Exception) {
                Log.e(TAG, "Native shutdown failed", error)
            }
        }
    }

    // Focus loss and projection loss can arrive together, including during a pending start.
    private fun pauseLocalPlayback() {
        if (isDestroyed) return
        val requests = listOfNotNull(executingRequest) + pendingCommands.map { it.request }
        if (PlaybackSessionActions.shouldPauseLocalPlayback(snapshot, requests)) {
            dispatchCoreCommand(PlaybackRequest(PlaybackCommandKind.TransportPause))
        }
    }

    // Playback commands are acknowledged only after Rust execution and Media3 synchronization.
    private fun dispatchPlayerCommand(request: PlaybackRequest): ListenableFuture<Void?> =
        Futures.transform(dispatchCoreCommand(request), { result ->
            PlaybackSessionCommands.requireSuccess(checkNotNull(result))
            null
        }, MoreExecutors.directExecutor())

    private fun dispatchCoreCommand(request: PlaybackRequest): ListenableFuture<SessionResult> {
        val completion = SettableFuture.create<SessionResult>()
        if (isDestroyed) {
            completion.set(failedResult("Playback service is shutting down"))
            return completion
        }
        pendingCommands.addLast(PendingCommand(request, completion))
        applySnapshot(coreSnapshot)
        triggerNotificationUpdate()
        updatePlaybackLifecycle()
        executeNextCommand()
        return completion
    }

    // Startup decisions observe the preceding command's applied output/state snapshot.
    private fun executeNextCommand() {
        if (isDestroyed || !isCoreReady || isProcessingCommand) return
        val pending = pendingCommands.removeFirstOrNull() ?: return
        val request = pending.request
        val completion = pending.completion
        isProcessingCommand = true
        executingRequest = request
        isProcessingPlaybackStart = request.canStartPlayback
        var requiresPlaybackStartup = false
        try {
            check(initializationError == null || request.kind in setOf(PlaybackCommandKind.Login, PlaybackCommandKind.Logout)) { initializationError.orEmpty() }
            requiresPlaybackStartup = request.canStartPlayback && snapshot.isLocalPlayback
            if (requiresPlaybackStartup) {
                startPlaybackForeground()
                check(audioFocus.acquire()) { "Audio focus is required to start playback" }
                pendingPlaybackStarts++
            }
        } catch (error: Exception) {
            executingRequest = null
            applySnapshot(coreSnapshot)
            triggerNotificationUpdate()
            completion.set(failedResult(error.message ?: "Playback startup failed"))
            isProcessingCommand = false
            isProcessingPlaybackStart = false
            mainHandler.post(::executeNextCommand)
            updatePlaybackLifecycle()
            return
        }
        coreExecutor.execute {
            var resultValue: String? = null
            var commandError: Exception? = null
            var nextSnapshot: PlaybackSnapshot? = null
            try {
                if (request.kind == PlaybackCommandKind.RestorePersistedSession) {
                    resultValue = hasRestoredSession.toString()
                } else {
                    check(RustCoreBridge.command(request.kind.action, request.arguments)) { "Core command failed" }
                    if (request.kind == PlaybackCommandKind.Login) hasRestoredSession = true
                    if (request.kind in setOf(PlaybackCommandKind.Shutdown, PlaybackCommandKind.Logout)) hasRestoredSession = false
                }
            } catch (error: Exception) {
                commandError = error
            }
            try {
                nextSnapshot = readSnapshot()
            } catch (error: Exception) {
                if (commandError == null) commandError = error
            }
            val result = if (commandError == null) SessionResult(SessionResult.RESULT_SUCCESS,
                Bundle().apply { resultValue?.let { putString(PlaybackSessionCommands.RESULT_KEY, it) } })
            else failedResult(commandError.message ?: "Playback command failed")
            mainHandler.post {
                if (requiresPlaybackStartup) pendingPlaybackStarts--
                executingRequest = null
                if (isDestroyed) {
                    completion.set(failedResult("Playback service disconnected"))
                } else {
                    if (request.kind == PlaybackCommandKind.Login && result.resultCode == SessionResult.RESULT_SUCCESS) initializationError = null
                    applySnapshot(nextSnapshot ?: coreSnapshot)
                    triggerNotificationUpdate()
                    completion.set(result)
                }
                isProcessingCommand = false
                isProcessingPlaybackStart = false
                executeNextCommand()
                updatePlaybackLifecycle()
            }
        }
    }

    // Media3 takes over notification management after the pending startup completes.
    override fun onUpdateNotificationAsync(session: MediaSession, startInForegroundRequired: Boolean): ListenableFuture<Void?> {
        // The browser token publishes PlaybackState only; it must never replace the phone notification.
        if (session !== playbackSessions?.notificationSession) return Futures.immediateVoidFuture()
        val generation = ++notificationUpdateGeneration
        if (isDestroyed || pendingPlaybackStarts > 0) return Futures.immediateFuture(null)
        return Futures.transform(super.onUpdateNotificationAsync(session, startInForegroundRequired), {
            if (!isDestroyed && generation == notificationUpdateGeneration) {
                PlaybackSessionLifecycle.shared.updateForegroundState(startInForegroundRequired)
            }
            null
        }, ContextCompat.getMainExecutor(this))
    }

    private fun startPlaybackForeground() {
        val session = checkNotNull(playbackSessions).notificationSession
        ContextCompat.startForegroundService(this, Intent(this, PlaybackService::class.java))
        ServiceCompat.startForeground(this, DefaultMediaNotificationProvider.DEFAULT_NOTIFICATION_ID,
            notificationProvider.createStartupNotification(session), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        notificationUpdateGeneration++
        PlaybackSessionLifecycle.shared.updateForegroundState(isForegroundRequired = true)
        if (!wakeLock.isHeld) wakeLock.acquire()
    }

    // Snapshots are read off the main thread and projected only on the player looper.
    private fun readSnapshot(): PlaybackSnapshot {
        val state = JSONObject(checkNotNull(RustCoreBridge.query("mediaSessionState", null)))
        val userData = if (state.getJSONObject("queue").optJSONArray("items")?.length()?.let { it > 0 } == true) {
            try {
                RustCoreBridge.query("getUserData", null)?.let(::JSONObject)
            } catch (error: Exception) {
                Log.w(TAG, "Favorite state is unavailable", error)
                null
            }
        } else null
        return PlaybackSnapshotMapper.fromPlayerState(state.getJSONObject("playerState"), state.getJSONObject("queue"),
            userData)
    }

    private fun applySnapshot(nextSnapshot: PlaybackSnapshot) {
        val previousSnapshot = snapshot
        val previousCoreItems = coreSnapshot.mediaItems
        coreSnapshot = nextSnapshot
        val requests = listOfNotNull(executingRequest) + pendingCommands.map { it.request }
        val pendingSnapshot = if (requests.isEmpty()) nextSnapshot else PlaybackSessionActions.projectPendingRequests(nextSnapshot, requests)
        val projected = if (nextSnapshot.mediaItems === previousCoreItems) {
            pendingSnapshot.copy(mediaItems = previousSnapshot.mediaItems)
        } else {
            val previousItems = previousSnapshot.mediaItems.associateBy { it.mediaId }
            pendingSnapshot.copy(mediaItems = pendingSnapshot.mediaItems.map { item ->
                val previousUri = previousItems[item.mediaId]?.mediaMetadata?.artworkUri
                val artwork = MediaArtworkContentProvider.retainRevision(previousUri, item.mediaMetadata.artworkUri)
                item.buildUpon().setMediaMetadata(item.mediaMetadata.buildUpon().setArtworkUri(artwork).build()).build()
            })
        }
        snapshot = projected
        sessionPlayer?.updateState(projected)
        if (previousSnapshot.isCurrentItemFavorite != projected.isCurrentItemFavorite ||
            previousSnapshot.isAutoplayEnabled != projected.isAutoplayEnabled ||
            previousSnapshot.isShuffleEnabled != projected.isShuffleEnabled ||
            previousSnapshot.repeatMode != projected.repeatMode ||
            (previousSnapshot.serializedCurrentMediaItem == null) != (projected.serializedCurrentMediaItem == null)) {
            playbackSessions?.updateButtons()
        }
        if (projected.hasPlaybackIntent && projected.isLocalPlayback) {
            if (!wakeLock.isHeld) wakeLock.acquire()
        } else if (pendingPlaybackStarts == 0) {
            audioFocus.release()
            if (wakeLock.isHeld) wakeLock.release()
        }
        if (!isProcessingCommand) updatePlaybackLifecycle()
    }

    // Preserve queued and executing starts before Media3 can observe their playback state.
    private fun updatePlaybackLifecycle() {
        if (isDestroyed) return
        PlaybackSessionLifecycle.shared.updatePlaybackState(
            hasPlaybackIntent = snapshot.hasPlaybackIntent,
            isPlaybackStarting = isProcessingPlaybackStart || pendingCommands.any { it.request.canStartPlayback },
        )
    }

    // Core events only schedule reads; a long Rust operation never blocks Android's main thread.
    private fun applyCoreEvent(payload: String) {
        val event = JSONObject(payload)
        val eventType = event.optString("type")
        if (isDestroyed) return
        if (eventType == "image_source_changed" || (eventType == "cache_cleared" && event.optString("cache") == "images")) {
            artworkRevision++
            val proxyId = if (eventType == "image_source_changed") event.optString("proxy_id").takeIf { it.isNotBlank() } ?: return else null
            val refreshed = snapshot.copy(mediaItems = snapshot.mediaItems.map { item ->
                val uri = MediaArtworkContentProvider.reviseUri(item.mediaMetadata.artworkUri, proxyId, artworkRevision)
                if (uri == null) item else item.buildUpon().setMediaMetadata(item.mediaMetadata.buildUpon().setArtworkUri(uri).build()).build()
            })
            snapshot = refreshed
            sessionPlayer?.updateState(refreshed)
            browser?.onCoreEvent(eventType, proxyId, artworkRevision)
            return
        }
        browser?.onCoreEvent(eventType, catalogEvent = event)
        when (eventType) {
            "player_state_changed" -> event.optJSONObject("player_state")?.let {
                snapshotRefresh.onPlayerState(coreSnapshot, it)
            }
            "queue_changed", "user_data_changed", "user_data_favorites_changed", "user_data_metadata_changed" ->
                snapshotRefresh.requestRefresh()
        }
    }

    private fun scheduleSnapshotRead() {
        coreExecutor.execute {
            val nextSnapshot = try {
                readSnapshot()
            } catch (error: Exception) {
                Log.e(TAG, "Snapshot refresh failed", error)
                null
            }
            mainHandler.post {
                if (!isDestroyed) snapshotRefresh.onReadCompleted(nextSnapshot)
            }
        }
    }

    // Session-bound error mapping.
    private fun failedResult(message: String): SessionResult = SessionResult(SessionResult.RESULT_ERROR_UNKNOWN,
        Bundle().apply { putString(PlaybackSessionCommands.ERROR_KEY, message) })
}
