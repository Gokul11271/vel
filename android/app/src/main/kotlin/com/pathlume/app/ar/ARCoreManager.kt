package com.pathlume.app.ar

import android.content.Context
import android.util.Log
import com.google.ar.core.ArCoreApk
import com.google.ar.core.Pose
import com.google.ar.core.TrackingState

class ARCoreManager(private val context: Context) {
    companion object {
        private const val TAG = "PATHLUME_AR"
    }

    val sessionManager = ARSessionManager(context)
    val poseManager = ARPoseManager()
    val anchorManager = ARAnchorManager()
    val renderer = ARRenderer()

    var isSessionActive: Boolean = false
        private set

    @Volatile
    var latestPoseData: ARPoseData? = null
        private set

    /**
     * The first answer from ARCore is often "still checking", so wait for the
     * final one. If it cannot tell (for example offline), let the session start
     * decide instead of telling the user their phone is unsupported.
     */
    fun checkARAvailability(onResult: (Boolean) -> Unit) {
        try {
            ArCoreApk.getInstance().checkAvailabilityAsync(context) { availability ->
                Log.i(TAG, "PATHLUME_AR CHECK_AVAILABILITY result=$availability")
                onResult(availability != ArCoreApk.Availability.UNSUPPORTED_DEVICE_NOT_CAPABLE)
            }
        } catch (t: Throwable) {
            Log.e(TAG, "PATHLUME_AR CHECK_AVAILABILITY_FAILED", t)
            onResult(false)
        }
    }

    enum class StartResult { STARTED, CAMERA_BUSY, FAILED }

    fun startARCoreSession(): StartResult {
        return try {
            if (sessionManager.arSession == null) {
                val session = sessionManager.createSession() ?: return StartResult.FAILED
                renderer.setSession(session)
            }
            // The app tries again while another user is still closing the camera.
            if (!sessionManager.resumeSession()) return StartResult.CAMERA_BUSY

            renderer.onFrameUpdateListener = { frame, _ ->
                val camera = frame.camera
                latestPoseData = poseManager.extractPose(
                    camera.pose,
                    camera.trackingState,
                    anchorManager.hasActiveAnchor()
                )
                renderer.activeAnchors = anchorManager.getActiveAnchors()
            }

            isSessionActive = true
            Log.i(TAG, "PATHLUME_AR SESSION_STARTED")
            StartResult.STARTED
        } catch (t: Throwable) {
            Log.e(TAG, "PATHLUME_AR SESSION_START_FAILED", t)
            isSessionActive = false
            StartResult.FAILED
        }
    }

    fun resumeARCoreSession() {
        if (isSessionActive) {
            Log.i(TAG, "PATHLUME_AR SESSION_RESUMED")
            sessionManager.resumeSession()
        }
    }

    fun pauseARCoreSession() {
        Log.i(TAG, "PATHLUME_AR SESSION_PAUSED")
        sessionManager.pauseSession()
        latestPoseData = null
    }

    fun stopARCoreSession() {
        Log.i(TAG, "PATHLUME_AR SESSION_STOPPED")
        isSessionActive = false
        // Detach first: this waits for the frame being drawn, so the render
        // thread can never touch a closed session.
        renderer.setSession(null)
        renderer.clearNavigationRoute()
        renderer.activeAnchors = emptyList()
        anchorManager.clearAnchors()
        sessionManager.destroySession()
        latestPoseData = null
    }

    fun placeTestMarker(): Boolean {
        val session = sessionManager.arSession ?: return false
        return try {
            val lastPose = latestPoseData
            val pose = if (lastPose != null) {
                // Half a metre in front of the camera, whichever way it faces.
                Pose(
                    floatArrayOf(lastPose.positionX, lastPose.positionY, lastPose.positionZ),
                    floatArrayOf(lastPose.rotationX, lastPose.rotationY, lastPose.rotationZ, lastPose.rotationW)
                ).compose(Pose.makeTranslation(0f, 0f, -0.5f)).extractTranslation()
            } else {
                Pose.makeTranslation(0f, -0.1f, -1.0f)
            }
            val anchor = anchorManager.createAnchorAtPose(session, pose)
            anchor != null
        } catch (t: Throwable) {
            Log.e(TAG, "placeTestMarker failed safely", t)
            false
        }
    }

    fun addNodeAnchor(x: Float, y: Float, z: Float): Boolean {
        Log.i(TAG, "PATHLUME_AR ANCHOR_CREATE_START pos=($x, $y, $z)")
        val session = sessionManager.arSession
        if (session == null) {
            Log.w(TAG, "PATHLUME_AR ANCHOR_CREATE_FAILED reason=null_session")
            return false
        }
        return try {
            val lastPose = latestPoseData
            Log.i(TAG, "PATHLUME_AR ANCHOR_CREATE_PRE_CHECK tracking_state=${lastPose?.trackingState ?: "UNKNOWN"}")

            val existing = anchorManager.getActiveAnchors().find { a ->
                val p = a.pose
                val dx = p.tx() - x
                val dy = p.ty() - y
                val dz = p.tz() - z
                (dx * dx + dy * dy + dz * dz) < 0.0025f
            }
            if (existing != null) {
                renderer.activeAnchors = anchorManager.getActiveAnchors()
                Log.i(TAG, "PATHLUME_AR ANCHOR_EXISTS pos=($x, $y, $z) count=${anchorManager.getActiveAnchors().size}")
                return true
            }

            val pose = Pose.makeTranslation(x, y, z)
            val anchor = anchorManager.createAnchorAtPose(session, pose)
            if (anchor != null) {
                renderer.activeAnchors = anchorManager.getActiveAnchors()
                val currentTracking = getTrackingState()
                Log.i(TAG, "PATHLUME_AR ANCHOR_CREATED id=${anchor.hashCode()} total_count=${anchorManager.getActiveAnchors().size}")
                Log.i(TAG, "PATHLUME_AR TRACKING_AFTER_ANCHOR state=$currentTracking")
                true
            } else {
                Log.w(TAG, "PATHLUME_AR ANCHOR_CREATE_FAILED pos=($x, $y, $z)")
                false
            }
        } catch (t: Throwable) {
            Log.e(TAG, "PATHLUME_AR ANCHOR_CREATE_EXCEPTION pos=($x, $y, $z)", t)
            false
        }
    }

    fun resetSession() {
        anchorManager.clearAnchors()
    }

    fun getCurrentPose(): ARPoseData? {
        return latestPoseData ?: ARPoseData(
            0f, 0f, 0f, 0f, 0f, 0f, 1f,
            TrackingState.STOPPED.name,
            System.currentTimeMillis(),
            anchorManager.hasActiveAnchor()
        )
    }

    fun getTrackingState(): String {
        return latestPoseData?.trackingState ?: TrackingState.STOPPED.name
    }

    fun setNavigationRoute(points: List<FloatArray>, destination: FloatArray?) {
        renderer.setNavigationRoute(points, destination)
    }

    fun clearNavigationRoute() {
        renderer.clearNavigationRoute()
    }

    fun getCameraDiagnostics(): Map<String, Any> {
        val session = sessionManager.arSession
        val config = try { session?.cameraConfig } catch (e: Exception) { null }
        val focusMode = try { session?.config?.focusMode?.name } catch (e: Exception) { "AUTO" }

        return mapOf(
            "cameraConfigResolution" to "${config?.textureSize?.width ?: 0}x${config?.textureSize?.height ?: 0}",
            "cameraConfigImageSize" to "${config?.imageSize?.width ?: 0}x${config?.imageSize?.height ?: 0}",
            "cameraConfigFps" to "${config?.fpsRange?.lower ?: 30}-${config?.fpsRange?.upper ?: 30}",
            "focusMode" to (focusMode ?: "AUTO"),
            "trackingState" to getTrackingState(),
            "anchorCount" to anchorManager.getActiveAnchors().size
        )
    }
}
