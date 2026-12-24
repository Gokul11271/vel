package com.pathlume.app.ar

import android.opengl.GLES20
import android.opengl.GLSurfaceView
import android.opengl.Matrix
import com.google.ar.core.Anchor
import com.google.ar.core.Frame
import com.google.ar.core.Plane
import com.google.ar.core.Session
import com.google.ar.core.TrackingState
import com.google.ar.core.exceptions.SessionPausedException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.nio.ShortBuffer
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10

class ARRenderer {
    companion object {
        private const val TAG = "PATHLUME_AR"
        private const val ARROW_VISIBLE_DISTANCE = 12f
        private const val RIBBON_WIDTH = 0.12f
    }

    // The session is used on the GL thread and closed on the main thread.
    private val sessionLock = Any()
    private var session: Session? = null
    private val floorEstimator = FloorEstimator()
    private var textureId: Int = -1
    private var isTextureInitialized = false

    private val projectionMatrix = FloatArray(16)
    private val viewMatrix = FloatArray(16)
    private val viewProjectionMatrix = FloatArray(16)
    private val modelMatrix = FloatArray(16)
    private val modelViewProjectionMatrix = FloatArray(16)

    // Camera Background Quad Shader & Buffers
    private val quadVertices = floatArrayOf(
        -1.0f, -1.0f, 0.0f,
         1.0f, -1.0f, 0.0f,
        -1.0f,  1.0f, 0.0f,
         1.0f,  1.0f, 0.0f
    )
    private val quadTexCoords = floatArrayOf(
        0.0f, 1.0f,
        1.0f, 1.0f,
        0.0f, 0.0f,
        1.0f, 0.0f
    )

    private lateinit var quadVertexBuffer: FloatBuffer
    private lateinit var quadTexCoordBufferOriginal: FloatBuffer
    private lateinit var quadTexCoordBufferTransformed: FloatBuffer

    private var cameraProgramHandle: Int = -1
    private var cameraPositionHandle: Int = -1
    private var cameraTexCoordHandle: Int = -1

    var displayRotationSupplier: (() -> Int)? = null

    // 3D Node Marker (Diamond / Pyramid Beacon) Program & Buffers
    private var programHandle: Int = -1
    private var positionHandle: Int = -1
    private var colorHandle: Int = -1
    private var mvpMatrixHandle: Int = -1

    private lateinit var vertexBuffer: FloatBuffer
    private lateinit var indexBuffer: ShortBuffer
    private lateinit var arrowTop: FloatBuffer
    private lateinit var arrowSides: FloatBuffer

    // 3D Diamond / Pyramid Beacon Vertices (Height: 0.30m, Width: 0.16m)
    private val beaconVertices = floatArrayOf(
        // Top pyramid tip
         0.00f,  0.15f,  0.00f, // 0
        // Middle diamond equator
        -0.08f,  0.00f,  0.08f, // 1
         0.08f,  0.00f,  0.08f, // 2
         0.08f,  0.00f, -0.08f, // 3
        -0.08f,  0.00f, -0.08f, // 4
        // Bottom pyramid tip
         0.00f, -0.15f,  0.00f  // 5
    )

    private val beaconIndices = shortArrayOf(
        // Upper pyramid faces
        0, 1, 2,  0, 2, 3,  0, 3, 4,  0, 4, 1,
        // Lower pyramid faces
        5, 2, 1,  5, 3, 2,  5, 4, 3,  5, 1, 4
    )

    @Volatile
    var activeAnchors: List<Anchor> = emptyList()
    var onFrameUpdateListener: ((Frame, Session) -> Unit)? = null

    /** Attach a session, or null to detach. Once this returns, the old one can be closed. */
    fun setSession(arSession: Session?) {
        synchronized(sessionLock) {
            session = arSession
            floorEstimator.reset()
            // A new session knows nothing about the display yet.
            lastDisplayRotation = -1
        }
    }

    /** The view whose GL context owns the texture and shaders below. */
    private var activeView: Any? = null

    /**
     * During a screen change the old and the new view exist together, each with
     * its own GL thread and context. Only the newest one may use the session.
     */
    fun forView(view: Any) = object : GLSurfaceView.Renderer {
        override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) = synchronized(sessionLock) {
            activeView = view
            lastDisplayRotation = -1
            createSurface()
        }

        override fun onSurfaceChanged(gl: GL10?, width: Int, height: Int) = synchronized(sessionLock) {
            if (activeView === view) changeSurface(width, height)
        }

        override fun onDrawFrame(gl: GL10?) = synchronized(sessionLock) {
            if (activeView === view) drawFrame() else GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT)
        }
    }

    fun releaseView(view: Any) = synchronized(sessionLock) {
        if (activeView === view) {
            activeView = null
            isTextureInitialized = false
        }
    }

    private fun createSurface() {
        GLES20.glClearColor(0.0f, 0.0f, 0.0f, 1.0f)
        GLES20.glEnable(GLES20.GL_DEPTH_TEST)

        // Initialize Camera OES Texture with Linear Filtering
        val textures = IntArray(1)
        GLES20.glGenTextures(1, textures, 0)
        textureId = textures[0]
        GLES20.glBindTexture(36197 /* GL_TEXTURE_EXTERNAL_OES */, textureId)
        GLES20.glTexParameteri(36197, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(36197, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(36197, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(36197, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        isTextureInitialized = true

        // Camera Background Quad Buffers
        quadVertexBuffer = ByteBuffer.allocateDirect(quadVertices.size * 4)
            .order(ByteOrder.nativeOrder())
            .asFloatBuffer()
            .put(quadVertices)
        quadVertexBuffer.position(0)

        quadTexCoordBufferOriginal = ByteBuffer.allocateDirect(quadTexCoords.size * 4)
            .order(ByteOrder.nativeOrder())
            .asFloatBuffer()
            .put(quadTexCoords)
        quadTexCoordBufferOriginal.position(0)

        quadTexCoordBufferTransformed = ByteBuffer.allocateDirect(quadTexCoords.size * 4)
            .order(ByteOrder.nativeOrder())
            .asFloatBuffer()

        // Camera Background Shaders
        val cameraVertexShaderCode = """
            attribute vec4 aPosition;
            attribute vec2 aTexCoord;
            varying vec2 vTexCoord;
            void main() {
                gl_Position = aPosition;
                vTexCoord = aTexCoord;
            }
        """.trimIndent()

        val cameraFragmentShaderCode = """
            #extension GL_OES_EGL_image_external : require
            precision mediump float;
            varying vec2 vTexCoord;
            uniform samplerExternalOES sTexture;
            void main() {
                gl_FragColor = texture2D(sTexture, vTexCoord);
            }
        """.trimIndent()

        val cameraVertexShader = loadShader(GLES20.GL_VERTEX_SHADER, cameraVertexShaderCode)
        val cameraFragmentShader = loadShader(GLES20.GL_FRAGMENT_SHADER, cameraFragmentShaderCode)
        cameraProgramHandle = GLES20.glCreateProgram().also {
            GLES20.glAttachShader(it, cameraVertexShader)
            GLES20.glAttachShader(it, cameraFragmentShader)
            GLES20.glLinkProgram(it)
        }

        // Initialize 3D Beacon Buffers
        vertexBuffer = ByteBuffer.allocateDirect(beaconVertices.size * 4)
            .order(ByteOrder.nativeOrder())
            .asFloatBuffer()
            .put(beaconVertices)
        vertexBuffer.position(0)

        indexBuffer = ByteBuffer.allocateDirect(beaconIndices.size * 2)
            .order(ByteOrder.nativeOrder())
            .asShortBuffer()
            .put(beaconIndices)
        indexBuffer.position(0)

        arrowTop = floatBuffer(ArrowMesh.top)
        arrowSides = floatBuffer(ArrowMesh.sides)

        // 3D Overlay Shaders
        val vertexShaderCode = """
            uniform mat4 uMVPMatrix;
            attribute vec4 vPosition;
            void main() {
                gl_Position = uMVPMatrix * vPosition;
            }
        """.trimIndent()

        val fragmentShaderCode = """
            precision mediump float;
            uniform vec4 vColor;
            void main() {
                gl_FragColor = vColor;
            }
        """.trimIndent()

        val vertexShader = loadShader(GLES20.GL_VERTEX_SHADER, vertexShaderCode)
        val fragmentShader = loadShader(GLES20.GL_FRAGMENT_SHADER, fragmentShaderCode)

        programHandle = GLES20.glCreateProgram().also {
            GLES20.glAttachShader(it, vertexShader)
            GLES20.glAttachShader(it, fragmentShader)
            GLES20.glLinkProgram(it)
        }
        positionHandle = GLES20.glGetAttribLocation(programHandle, "vPosition")
        colorHandle = GLES20.glGetUniformLocation(programHandle, "vColor")
        mvpMatrixHandle = GLES20.glGetUniformLocation(programHandle, "uMVPMatrix")
    }

    private var surfaceWidth = 0
    private var surfaceHeight = 0
    private var lastDisplayRotation = -1
    private var lastDisplayWidth = -1
    private var lastDisplayHeight = -1

    private fun changeSurface(width: Int, height: Int) {
        surfaceWidth = width
        surfaceHeight = height
        GLES20.glViewport(0, 0, width, height)
    }

    private var frameCount = 0L

    private fun drawFrame() {
        GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT or GLES20.GL_DEPTH_BUFFER_BIT)
        frameCount++

        val currentSession = session
        if (currentSession == null || !isTextureInitialized || surfaceWidth == 0 || surfaceHeight == 0) return

        try {
            val rotation = displayRotationSupplier?.invoke() ?: 0
            if (rotation != lastDisplayRotation || surfaceWidth != lastDisplayWidth || surfaceHeight != lastDisplayHeight) {
                currentSession.setDisplayGeometry(rotation, surfaceWidth, surfaceHeight)
                lastDisplayRotation = rotation
                lastDisplayWidth = surfaceWidth
                lastDisplayHeight = surfaceHeight
            }
            currentSession.setCameraTextureName(textureId)
            val frame = currentSession.update()

            onFrameUpdateListener?.invoke(frame, currentSession)
            if (frame.timestamp != 0L) drawCameraBackground(frame)

            // Without tracking the camera pose is stale, so anything drawn would
            // stick to the screen instead of the floor.
            if (frame.camera.trackingState == TrackingState.TRACKING) drawScene(frame, currentSession)
        } catch (e: SessionPausedException) {
            // Expected while the session is starting or the app is in the background.
        } catch (e: Exception) {
            android.util.Log.e(TAG, "PATHLUME_AR FRAME_UPDATE_ERROR frame=$frameCount", e)
        } finally {
            GLES20.glDepthMask(true)
            GLES20.glEnable(GLES20.GL_DEPTH_TEST)
        }
    }

    private fun drawScene(frame: Frame, currentSession: Session) {
        val camera = frame.camera
        camera.getProjectionMatrix(projectionMatrix, 0, 0.1f, 100.0f)
        camera.getViewMatrix(viewMatrix, 0)
        Matrix.multiplyMM(viewProjectionMatrix, 0, projectionMatrix, 0, viewMatrix, 0)

        val cameraPose = camera.pose
        val planes = currentSession.getAllTrackables(Plane::class.java)
            .filter {
                it.trackingState == TrackingState.TRACKING && it.subsumedBy == null &&
                    it.type == Plane.Type.HORIZONTAL_UPWARD_FACING
            }
            .map { PlaneSample(it.centerPose.ty(), it.extentX * it.extentZ) }
        val floorY = floorEstimator.update(cameraPose.ty(), planes)

        for (anchor in activeAnchors) {
            if (anchor.trackingState != TrackingState.TRACKING) continue
            // Nodes are recorded at phone height; show them just above the floor.
            Matrix.setIdentityM(modelMatrix, 0)
            Matrix.translateM(modelMatrix, 0, anchor.pose.tx(), floorY + 0.2f, anchor.pose.tz())
            drawBeacon(0.0f, 0.95f, 1.0f)
        }

        val route = routeGeometry ?: return
        if (route.ribbonVertexCount > 0) {
            GLES20.glEnable(GLES20.GL_BLEND)
            GLES20.glBlendFunc(GLES20.GL_SRC_ALPHA, GLES20.GL_ONE_MINUS_SRC_ALPHA)
            Matrix.setIdentityM(modelMatrix, 0)
            Matrix.translateM(modelMatrix, 0, 0f, floorY + 0.01f, 0f)
            drawTriangles(route.ribbon, route.ribbonVertexCount, 0.0f, 0.75f, 1.0f, 0.45f)
            GLES20.glDisable(GLES20.GL_BLEND)
        }

        for (arrow in route.arrows) {
            val dx = arrow.x - cameraPose.tx()
            val dz = arrow.z - cameraPose.tz()
            if (dx * dx + dz * dz > ARROW_VISIBLE_DISTANCE * ARROW_VISIBLE_DISTANCE) continue
            Matrix.setIdentityM(modelMatrix, 0)
            Matrix.translateM(modelMatrix, 0, arrow.x, floorY + 0.03f, arrow.z)
            Matrix.rotateM(modelMatrix, 0, arrow.yawDegrees, 0f, 1f, 0f)
            // Darker sides make the arrow read as a solid object.
            drawTriangles(arrowSides, ArrowMesh.sides.size / 3, 0.0f, 0.35f, 0.55f, 1.0f)
            drawTriangles(arrowTop, ArrowMesh.top.size / 3, 0.0f, 0.95f, 1.0f, 1.0f)
        }

        route.destination?.let { dest ->
            Matrix.setIdentityM(modelMatrix, 0)
            Matrix.translateM(modelMatrix, 0, dest[0], floorY + 0.6f, dest[2])
            Matrix.scaleM(modelMatrix, 0, 2f, 2f, 2f)
            drawBeacon(1.0f, 0.84f, 0.0f)
        }
    }

    private fun drawCameraBackground(frame: Frame) {
        quadTexCoordBufferOriginal.rewind()
        quadTexCoordBufferTransformed.rewind()
        frame.transformDisplayUvCoords(quadTexCoordBufferOriginal, quadTexCoordBufferTransformed)
        quadTexCoordBufferTransformed.rewind()

        GLES20.glDisable(GLES20.GL_DEPTH_TEST)
        GLES20.glDepthMask(false)
        GLES20.glUseProgram(cameraProgramHandle)

        cameraPositionHandle = GLES20.glGetAttribLocation(cameraProgramHandle, "aPosition")
        GLES20.glEnableVertexAttribArray(cameraPositionHandle)
        GLES20.glVertexAttribPointer(cameraPositionHandle, 3, GLES20.GL_FLOAT, false, 0, quadVertexBuffer)

        cameraTexCoordHandle = GLES20.glGetAttribLocation(cameraProgramHandle, "aTexCoord")
        GLES20.glEnableVertexAttribArray(cameraTexCoordHandle)
        GLES20.glVertexAttribPointer(cameraTexCoordHandle, 2, GLES20.GL_FLOAT, false, 0, quadTexCoordBufferTransformed)

        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glBindTexture(36197 /* GL_TEXTURE_EXTERNAL_OES */, textureId)
        val samplerHandle = GLES20.glGetUniformLocation(cameraProgramHandle, "sTexture")
        GLES20.glUniform1i(samplerHandle, 0)

        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)

        GLES20.glDisableVertexAttribArray(cameraPositionHandle)
        GLES20.glDisableVertexAttribArray(cameraTexCoordHandle)
        GLES20.glDepthMask(true)
        GLES20.glEnable(GLES20.GL_DEPTH_TEST)
    }

    /** Draw with [modelMatrix] applied. */
    private fun drawTriangles(vertices: FloatBuffer, vertexCount: Int, r: Float, g: Float, b: Float, a: Float) {
        bindOverlay(vertices, r, g, b, a)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLES, 0, vertexCount)
        GLES20.glDisableVertexAttribArray(positionHandle)
    }

    private fun drawBeacon(r: Float, g: Float, b: Float) {
        bindOverlay(vertexBuffer, r, g, b, 1f)
        GLES20.glDrawElements(GLES20.GL_TRIANGLES, beaconIndices.size, GLES20.GL_UNSIGNED_SHORT, indexBuffer)
        GLES20.glDisableVertexAttribArray(positionHandle)
    }

    private fun bindOverlay(vertices: FloatBuffer, r: Float, g: Float, b: Float, a: Float) {
        Matrix.multiplyMM(modelViewProjectionMatrix, 0, viewProjectionMatrix, 0, modelMatrix, 0)
        GLES20.glUseProgram(programHandle)
        GLES20.glEnableVertexAttribArray(positionHandle)
        GLES20.glVertexAttribPointer(positionHandle, 3, GLES20.GL_FLOAT, false, 12, vertices)
        GLES20.glUniform4f(colorHandle, r, g, b, a)
        GLES20.glUniformMatrix4fv(mvpMatrixHandle, 1, false, modelViewProjectionMatrix, 0)
    }

    private class RouteGeometry(
        val ribbon: FloatBuffer,
        val ribbonVertexCount: Int,
        val arrows: List<FloorArrow>,
        val destination: FloatArray?
    )

    @Volatile
    private var routeGeometry: RouteGeometry? = null

    /** Builds the geometry once here rather than on every frame. */
    fun setNavigationRoute(points: List<FloatArray>, dest: FloatArray?) {
        val ribbon = RouteLayout.ribbon(points, RIBBON_WIDTH)
        routeGeometry = RouteGeometry(floatBuffer(ribbon), ribbon.size / 3, RouteLayout.arrows(points), dest)
    }

    fun clearNavigationRoute() {
        routeGeometry = null
    }

    private fun floatBuffer(values: FloatArray): FloatBuffer =
        ByteBuffer.allocateDirect(values.size * 4)
            .order(ByteOrder.nativeOrder())
            .asFloatBuffer()
            .apply { put(values); position(0) }

    private fun loadShader(type: Int, shaderCode: String): Int {
        return GLES20.glCreateShader(type).also { shader ->
            GLES20.glShaderSource(shader, shaderCode)
            GLES20.glCompileShader(shader)
        }
    }
}
