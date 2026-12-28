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
                trackingProblem = camera.trackingFailureReason.name
                latestAnchors = anchorManager.currentPoses().map { (id, pose) -> poseMap(id, pose) }
                renderer.activeAnchors = anchorManager.visibleAnchors()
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
        trackingProblem = "NONE"
        latestAnchors = emptyList()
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
            anchorManager.create(session, pose, isVisible = true) != null
        } catch (t: Throwable) {
            Log.e(TAG, "placeTestMarker failed safely", t)
            false
        }
    }

    /**
     * Fixes the place where the phone is at this moment and returns the anchor's
     * id and pose, or null without tracking. The pose is level: it only keeps the
     * direction the phone faces.
     */
    fun addAnchorHere(isVisible: Boolean): Map<String, Any>? {
        val session = sessionManager.arSession ?: return null
        val camera = latestPoseData ?: return null
        if (camera.trackingState != TrackingState.TRACKING.name) return null
        val rotation = levelRotation(camera.rotationX, camera.rotationY, camera.rotationZ, camera.rotationW)
        val pose = Pose(floatArrayOf(camera.positionX, camera.positionY, camera.positionZ), rotation)
        val id = anchorManager.create(session, pose, isVisible) ?: return null
        renderer.activeAnchors = anchorManager.visibleAnchors()
        return poseMap(id, pose)
    }

    fun removeAnchor(id: Int) {
        anchorManager.remove(id)
        renderer.activeAnchors = anchorManager.visibleAnchors()
    }

    /** Why ARCore does not know the position, or NONE. */
    @Volatile
    var trackingProblem: String = "NONE"
        private set

    /** The anchors as they were in the same frame as [latestPoseData]. */
    @Volatile
    var latestAnchors: List<Map<String, Any>> = emptyList()
        private set

    private fun poseMap(id: Int, pose: Pose): Map<String, Any> = mapOf(
        "id" to id,
        "position" to mapOf("x" to pose.tx(), "y" to pose.ty(), "z" to pose.tz()),
        "rotation" to mapOf("x" to pose.qx(), "y" to pose.qy(), "z" to pose.qz(), "w" to pose.qw())
    )

    fun resetSession() {
        anchorManager.clearAnchors()
        latestAnchors = emptyList()
        renderer.activeAnchors = emptyList()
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

    fun setNavigationRoute(points: List<FloatArray>, destination: FloatArray?, showAll: Boolean) {
        renderer.setNavigationRoute(points, destination, showAll)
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
            "anchorCount" to anchorManager.count()
        )
    }
}
