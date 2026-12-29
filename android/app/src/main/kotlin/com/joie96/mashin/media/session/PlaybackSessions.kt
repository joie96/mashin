package com.joie96.mashin.media.session

import android.app.PendingIntent
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.CommandButton
import androidx.media3.session.MediaLibraryService
import androidx.media3.session.MediaLibraryService.MediaLibrarySession
import androidx.media3.session.MediaSession
import com.joie96.mashin.BuildConfig

/** Main-looper projections of one player. Only the primary token owns the system notification. */
@UnstableApi
internal class PlaybackSessions(
    private val service: MediaLibraryService,
    private val player: Player,
    private val trackMenuButton: CommandButton,
    private val sessionActivity: PendingIntent?,
    private val callback: PlaybackSessionCallback,
) : AutoCloseable {
    companion object {
        const val LEGACY_BROWSER_ID = "legacy-browser"
    }

    val notificationSession = createSession("").also(service::addSession)
    private var legacyBrowserSession: MediaLibrarySession? = null

    // Android caches the browser binder across rebinds. Keep its token until service shutdown.
    fun onLegacyBrowserUnbound() {
        legacyBrowserSession?.let(callback::onLegacyBrowserUnbound)
    }

    override fun close() {
        for (session in listOfNotNull(legacyBrowserSession, notificationSession)) {
            if (service.isSessionAdded(session)) service.removeSession(session)
            session.release()
        }
        legacyBrowserSession = null
    }

    fun updateButtons() {
        callback.updateButtons(notificationSession)
        legacyBrowserSession?.let(callback::updateButtons)
    }

    // Media3 binds legacy browsers with a placeholder before the actual package is known.
    fun sessionFor(controller: MediaSession.ControllerInfo): MediaLibrarySession {
        if (BuildConfig.FLAVOR != "mobile" || controller.controllerVersion != MediaSession.ControllerInfo.LEGACY_CONTROLLER_VERSION) {
            return notificationSession
        }
        return legacyBrowserSession ?: createSession(LEGACY_BROWSER_ID).also { legacyBrowserSession = it }
    }

    private fun createSession(id: String): MediaLibrarySession = MediaLibrarySession.Builder(service, player, callback)
        .setId(id)
        .setCommandButtonsForMediaItems(listOf(trackMenuButton))
        .apply { sessionActivity?.let { setSessionActivity(it) } }
        .setMediaButtonPreferences(callback.platformButtons(id))
        .build()
}