package com.joie96.mashin.media.session

import android.os.Bundle
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.CommandButton
import androidx.media3.session.LibraryResult
import androidx.media3.session.MediaLibraryService
import androidx.media3.session.MediaSession
import androidx.media3.session.SessionCommand
import androidx.media3.session.SessionResult
import com.joie96.mashin.media.library.MediaLibraryBrowser
import com.joie96.mashin.media.library.TrackContextMenu
import com.google.common.collect.ImmutableList
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture

@UnstableApi
internal class PlaybackSessionCallback(
    private val packageName: String,
    private val browser: MediaLibraryBrowser,
    private val readSnapshot: () -> PlaybackSnapshot = { PlaybackSnapshot.empty() },
    private val dispatchCommand: (PlaybackRequest) -> ListenableFuture<SessionResult>,
) : MediaLibraryService.MediaLibrarySession.Callback {
    private var hasLegacyAutoBrowser = false

    // Session access: app-only lifecycle commands, standard media access for other controllers.
    override fun onConnect(session: MediaSession, controller: MediaSession.ControllerInfo): MediaSession.ConnectionResult {
        val isAuto = isAutoController(session, controller)
        if (isAuto && session.id == PlaybackSessions.LEGACY_BROWSER_ID &&
            controller.controllerVersion == MediaSession.ControllerInfo.LEGACY_CONTROLLER_VERSION) {
            setLegacyAutoLayout(session, true)
        }
        return connectionResult(session, controller, isAuto)
    }

    override fun onDisconnected(session: MediaSession, controller: MediaSession.ControllerInfo) {
        browser.onDisconnected(session, controller)
    }

    // Legacy transport controllers time out even during playback. Only unbinding ends browsing.
    fun onLegacyBrowserUnbound(session: MediaSession) {
        browser.onLegacyBrowserUnbound(session)
        setLegacyAutoLayout(session, false)
    }

    // Legacy clients read the token's PlaybackState; modern Auto clients accept individual overrides.
    fun updateButtons(session: MediaSession) {
        session.setMediaButtonPreferences(platformButtons(session.id))
        if (session.id == PlaybackSessions.LEGACY_BROWSER_ID) return
        val automotiveButtons by lazy { PlaybackSessionActions.buttons(readSnapshot(), isAutomotive = true) }
        for (controller in session.connectedControllers) {
            if (controller.controllerVersion != MediaSession.ControllerInfo.LEGACY_CONTROLLER_VERSION &&
                isAutoController(session, controller)) {
                session.setMediaButtonPreferences(controller, automotiveButtons)
            }
        }
    }

    fun platformButtons(sessionId: String): List<CommandButton> =
        PlaybackSessionActions.buttons(readSnapshot(), usesAutoLayout(sessionId))

    // Only the browser token's internal Media3 controller may mirror the Auto layout to PlaybackState.
    private fun setLegacyAutoLayout(session: MediaSession, isAutomotive: Boolean) {
        if (hasLegacyAutoBrowser == isAutomotive) return
        hasLegacyAutoBrowser = isAutomotive
        session.mediaNotificationControllerInfo?.let { controller ->
            val result = connectionResult(session, controller, isAuto = false)
            session.setAvailableCommands(controller, result.availableSessionCommands, result.availablePlayerCommands)
        }
        updateButtons(session)
    }

    private fun connectionResult(session: MediaSession, controller: MediaSession.ControllerInfo,
        isAuto: Boolean): MediaSession.ConnectionResult {
        val isAutomotive = isAuto || (usesAutoLayout(session.id) && session.isMediaNotificationController(controller))
        val commands = MediaSession.ConnectionResult.DEFAULT_SESSION_AND_LIBRARY_COMMANDS.buildUpon()
        if (controller.packageName == packageName) commands.add(PlaybackSessionCommands.execute)
        if (isAuto) commands.add(TrackContextMenu.openCommand)
        if (controller.packageName == packageName || controller.isTrusted || session.isMediaNotificationController(controller)) {
            PlaybackSessionActions.commands.forEach(commands::add)
            if (isAutomotive) commands.add(PlaybackSessionActions.toggleAutoplay)
        }
        return MediaSession.ConnectionResult.AcceptedResultBuilder()
            .setAvailableSessionCommands(commands.build())
            .setAvailablePlayerCommands(if (isAutomotive) MediaSession.ConnectionResult.DEFAULT_PLAYER_COMMANDS.buildUpon()
                .remove(Player.COMMAND_SEEK_TO_PREVIOUS)
                .remove(Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM)
                .build() else MediaSession.ConnectionResult.DEFAULT_PLAYER_COMMANDS)
            .apply {
                if (isAutomotive) setMediaButtonPreferences(PlaybackSessionActions.buttons(readSnapshot(), isAutomotive = true))
            }
            .build()
    }

    private fun usesAutoLayout(sessionId: String): Boolean =
        sessionId == PlaybackSessions.LEGACY_BROWSER_ID && hasLegacyAutoBrowser

    private fun isAutoController(session: MediaSession, controller: MediaSession.ControllerInfo): Boolean =
        controller.isTrusted && !session.isMediaNotificationController(controller) &&
            (session.isAutoCompanionController(controller) || session.isAutomotiveController(controller))

    // Custom commands preserve the service's asynchronous acknowledgement.
    override fun onCustomCommand(
        session: MediaSession,
        controller: MediaSession.ControllerInfo,
        customCommand: SessionCommand,
        args: Bundle,
    ): ListenableFuture<SessionResult> {
        return try {
            if (customCommand.customAction == TrackContextMenu.openCommand.customAction) {
                if (!isAutoController(session, controller)) {
                    Futures.immediateFuture(SessionResult(SessionResult.RESULT_ERROR_PERMISSION_DENIED))
                } else {
                    Futures.immediateFuture(browser.openTrackMenu(controller, args))
                }
            } else if (customCommand.customAction == PlaybackSessionCommands.execute.customAction) {
                if (controller.packageName != packageName) {
                    Futures.immediateFuture(SessionResult(SessionResult.RESULT_ERROR_PERMISSION_DENIED))
                } else {
                    dispatchCommand(PlaybackSessionCommands.decode(args))
                }
            } else if (controller.packageName == packageName || controller.isTrusted || session.isMediaNotificationController(controller)) {
                val request = PlaybackSessionActions.request(customCommand, readSnapshot())
                if (request == null) Futures.immediateFuture(SessionResult(SessionResult.RESULT_ERROR_NOT_SUPPORTED))
                else dispatchCommand(request)
            } else {
                Futures.immediateFuture(SessionResult(SessionResult.RESULT_ERROR_PERMISSION_DENIED))
            }
        } catch (error: IllegalArgumentException) {
            Futures.immediateFuture(SessionResult(SessionResult.RESULT_ERROR_BAD_VALUE,
                Bundle().apply { putString(PlaybackSessionCommands.ERROR_KEY, error.message) }))
        }
    }

    // Explicit forwarding is required for Java default callbacks used by legacy browsers.
    override fun onSubscribe(session: MediaLibraryService.MediaLibrarySession, controller: MediaSession.ControllerInfo,
        parentId: String, params: MediaLibraryService.LibraryParams?): ListenableFuture<LibraryResult<Void>> =
        browser.onSubscribe(session, controller, parentId, params)

    override fun onUnsubscribe(session: MediaLibraryService.MediaLibrarySession, controller: MediaSession.ControllerInfo,
        parentId: String): ListenableFuture<LibraryResult<Void>> = browser.onUnsubscribe(session, controller, parentId)

    override fun onSetMediaItems(
        session: MediaSession,
        controller: MediaSession.ControllerInfo,
        mediaItems: List<MediaItem>,
        startIndex: Int,
        startPositionMs: Long,
    ): ListenableFuture<MediaSession.MediaItemsWithStartPosition> =
        browser.onSetMediaItems(session, controller, mediaItems, startIndex, startPositionMs)

    override fun onGetLibraryRoot(
        session: MediaLibraryService.MediaLibrarySession,
        controller: MediaSession.ControllerInfo,
        params: MediaLibraryService.LibraryParams?,
    ): ListenableFuture<LibraryResult<MediaItem>> = browser.onGetLibraryRoot(session, controller, params)

    // Auto doesn't support paging. Never use a previous screen's page offset for a new list.
    override fun onGetChildren(
        session: MediaLibraryService.MediaLibrarySession,
        controller: MediaSession.ControllerInfo,
        parentId: String,
        page: Int,
        pageSize: Int,
        params: MediaLibraryService.LibraryParams?,
    ): ListenableFuture<LibraryResult<ImmutableList<MediaItem>>> =
        if (page >= 0 && pageSize > 0 && isAutoController(session, controller)) {
            browser.autoChildren(session, controller, parentId, params)
        } else {
            browser.onGetChildren(session, controller, parentId, page, pageSize, params)
        }

    override fun onGetItem(
        session: MediaLibraryService.MediaLibrarySession,
        controller: MediaSession.ControllerInfo,
        mediaId: String,
    ): ListenableFuture<LibraryResult<MediaItem>> = browser.onGetItem(session, controller, mediaId)

    override fun onSearch(
        session: MediaLibraryService.MediaLibrarySession,
        controller: MediaSession.ControllerInfo,
        query: String,
        params: MediaLibraryService.LibraryParams?,
    ): ListenableFuture<LibraryResult<Void>> = browser.onSearch(session, controller, query, params)

    override fun onGetSearchResult(
        session: MediaLibraryService.MediaLibrarySession,
        controller: MediaSession.ControllerInfo,
        query: String,
        page: Int,
        pageSize: Int,
        params: MediaLibraryService.LibraryParams?,
    ): ListenableFuture<LibraryResult<ImmutableList<MediaItem>>> =
        browser.onGetSearchResult(session, controller, query, page, pageSize, params)

}
