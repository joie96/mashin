package com.joie96.mashin.media

import com.joie96.mashin.BuildConfig

/** Requests service stops on the main thread; Android bindings retain ownership until onDestroy. */
internal class PlaybackSessionLifecycle(private val shouldStopOnTaskClose: Boolean = false) {
    companion object {
        val shared = PlaybackSessionLifecycle(shouldStopOnTaskClose = BuildConfig.FLAVOR == "tv")
    }

    private val activities = mutableSetOf<Any>()
    private var isActivityRecreating = false
    private var shouldKeepSessionForPlayback = false
    private var isForegroundRequired = false
    private var hasRequestedServiceStop = false
    private var requestServiceStop: ((Boolean) -> Unit)? = null

    // Session ownership and activity lifecycle.
    fun attachSession(requestServiceStop: (Boolean) -> Unit) {
        this.requestServiceStop = requestServiceStop
        hasRequestedServiceStop = false
    }

    fun detachSession() {
        requestServiceStop = null
        shouldKeepSessionForPlayback = false
        isForegroundRequired = false
        hasRequestedServiceStop = false
    }

    fun attachActivity(activity: Any) {
        activities.add(activity)
        isActivityRecreating = false
        hasRequestedServiceStop = false
    }

    fun detachActivity(activity: Any, isChangingConfigurations: Boolean, isFinishing: Boolean = false) {
        if (!activities.remove(activity)) return
        isActivityRecreating = isChangingConfigurations
        val isClosingTask = isFinishing && !isChangingConfigurations && activities.isEmpty()
        requestStopIfNeeded(isClosingTask)
    }

    fun removeActivityTask() {
        activities.clear()
        isActivityRecreating = false
        requestStopIfNeeded(isClosingTask = true)
    }

    // Media3 owns the paused foreground grace; queued starts also prevent service stops.
    fun updatePlaybackState(hasPlaybackIntent: Boolean, isPlaybackStarting: Boolean) {
        val shouldKeepSession = hasPlaybackIntent || isPlaybackStarting
        if (shouldKeepSessionForPlayback == shouldKeepSession) return
        shouldKeepSessionForPlayback = shouldKeepSession
        requestStopIfNeeded()
    }

    fun updateForegroundState(isForegroundRequired: Boolean) {
        this.isForegroundRequired = isForegroundRequired
        requestStopIfNeeded()
    }

    // stopSelf relinquishes started ownership without releasing sessions held by bound browsers.
    private fun requestStopIfNeeded(isClosingTask: Boolean = false) {
        val shouldReleaseSession = shouldStopOnTaskClose && isClosingTask
        if (!shouldReleaseSession &&
            (activities.isNotEmpty() || isActivityRecreating || shouldKeepSessionForPlayback || isForegroundRequired)) {
            hasRequestedServiceStop = false
            return
        }
        val requestStop = requestServiceStop ?: return
        if (hasRequestedServiceStop && !shouldReleaseSession) return
        hasRequestedServiceStop = true
        requestStop(shouldReleaseSession)
    }
}