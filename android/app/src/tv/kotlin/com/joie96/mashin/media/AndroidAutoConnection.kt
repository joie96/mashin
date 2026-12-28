package com.joie96.mashin.media

import android.content.Context

/** The TV flavor has no Android Auto projection or car library dependency. */
@Suppress("UNUSED_PARAMETER")
internal class AndroidAutoConnection(context: Context, onDisconnected: () -> Unit) : AutoCloseable {
    override fun close() = Unit
}
