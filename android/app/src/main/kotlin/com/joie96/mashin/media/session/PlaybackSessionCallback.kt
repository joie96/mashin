package com.joie96.mashin.media.session

import android.os.Bundle
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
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
    private val legacyAutoControllers = mutableSetOf<MediaSession.ControllerInfo>()

    // Session access: app-only lifecycle commands, standard media access for other controllers.
    override fun onConnect(session: MediaSession, controller: MediaSession.ControllerInfo): MediaSession.ConnectionResult {
        val isAuto = isAutoController(session, controller)
        if (isAuto && controller.controllerVersion == MediaSession.ControllerInfo.LEGACY_CONTROLLER_VERSION &&
            legacyAutoControllers.add(controller) && legacyAutoControllers.size == 1) {
            updatePlatformControls(session)
        }
        return connectionResult(session, controller, usesAutomotiveLayout(session, controller))
    }

    private fun connectionResult(session: MediaSession, controller: MediaSession.ControllerInfo,
        isAutomotive: Boolean): MediaSession.ConnectionResult {
        val commands = MediaSession.ConnectionResult.DEFAULT_SESSION_AND_LIBRARY_COMMANDS.buildUpon()
        if (controller.packageName == packageName) commands.add(PlaybackSessionCommands.execute)
        if (isAutoController(session, controller)) commands.add(TrackContextMenu.openCommand)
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

    // Legacy Android Auto reads the shared platform playback state through the notification controller.
    override fun onDisconnected(session: MediaSession, controller: MediaSession.ControllerInfo) {
        if (legacyAutoControllers.remove(controller) && legacyAutoControllers.isEmpty()) updatePlatformControls(session)
        browser.onDisconnected(session, controller)
    }

    fun updateButtons(session: MediaSession) {
        val snapshot = readSnapshot()
        session.setMediaButtonPreferences(PlaybackSessionActions.buttons(snapshot))
        val automotiveButtons by lazy { PlaybackSessionActions.buttons(snapshot, isAutomotive = true) }
        for (controller in session.connectedControllers) {
            if (controller.controllerVersion != MediaSession.ControllerInfo.LEGACY_CONTROLLER_VERSION &&
                usesAutomotiveLayout(session, controller)) {
                session.setMediaButtonPreferences(controller, automotiveButtons)
            }
        }
    }

    private fun updatePlatformControls(session: MediaSession) {
        val controller = session.mediaNotificationControllerInfo ?: return
        val result = connectionResult(session, controller, isAutomotive = legacyAutoControllers.isNotEmpty())
        session.setAvailableCommands(controller, result.availableSessionCommands, result.availablePlayerCommands)
        session.setMediaButtonPreferences(controller, PlaybackSessionActions.buttons(readSnapshot(), legacyAutoControllers.isNotEmpty()))
    }

    private fun usesAutomotiveLayout(session: MediaSession, controller: MediaSession.ControllerInfo): Boolean =
        isAutoController(session, controller) ||
            (legacyAutoControllers.isNotEmpty() && session.isMediaNotificationController(controller))

    private fun isAutoController(session: MediaSession, controller: MediaSession.ControllerInfo): Boolean =
        controller.isTrusted && (session.isAutoCompanionController(controller) || session.isAutomotiveController(controller))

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
            browser.onGetChildren(session, controller, parentId, 0, Int.MAX_VALUE, params)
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
