package com.pathlume.app.ar

import android.util.Log
import com.google.ar.core.Anchor
import com.google.ar.core.Pose
import com.google.ar.core.Session
import com.google.ar.core.TrackingState
import java.util.concurrent.CopyOnWriteArrayList

/**
 * Fixed places in the building. ARCore corrects its coordinates while it learns
 * the surroundings, so only the current pose of an anchor says where the place
 * is now; the numbers from when it was created go out of date.
 */
class ARAnchorManager {
    companion object {
        private const val TAG = "PATHLUME_AR"
    }

    private class Entry(val id: Int, val anchor: Anchor, val isVisible: Boolean)

    private val entries = CopyOnWriteArrayList<Entry>()
    private var nextId = 1

    /** Returns the id of the new anchor, or null if ARCore could not create it. */
    fun create(session: Session, pose: Pose, isVisible: Boolean): Int? {
        return try {
            val entry = Entry(nextId++, session.createAnchor(pose), isVisible)
            entries.add(entry)
            Log.i(TAG, "PATHLUME_AR ANCHOR_CREATED id=${entry.id} count=${entries.size}")
            entry.id
        } catch (e: Exception) {
            Log.e(TAG, "PATHLUME_AR ANCHOR_FAILED", e)
            null
        }
    }

    /** Where the anchors are in the coordinates of the current frame. */
    fun currentPoses(): Map<Int, Pose> =
        entries.filter { it.anchor.trackingState == TrackingState.TRACKING }.associate { it.id to it.anchor.pose }

    fun remove(id: Int) {
        val entry = entries.find { it.id == id } ?: return
        entries.remove(entry)
        entry.anchor.detach()
    }

    fun clearAnchors() {
        for (entry in entries) entry.anchor.detach()
        entries.clear()
    }

    fun visibleAnchors(): List<Anchor> = entries.filter { it.isVisible }.map { it.anchor }
    fun count(): Int = entries.size
    fun hasActiveAnchor(): Boolean = entries.isNotEmpty()
}
