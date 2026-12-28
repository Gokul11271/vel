package com.pathlume.app.ar

import android.content.Context
import android.opengl.GLSurfaceView
import android.util.Log
import android.view.View
import io.flutter.plugin.platform.PlatformView

class NativeARView(
    context: Context,
    private val id: Int,
    creationParams: Map<String, Any>?,
    private val arCoreManager: ARCoreManager
) : PlatformView {

    companion object {
        private const val TAG = "PATHLUME_AR"
    }

    private val glSurfaceView: GLSurfaceView = GLSurfaceView(context).apply {
        // Nobody touches the screen while walking; it must not switch off.
        keepScreenOn = true
        preserveEGLContextOnPause = true
        setEGLContextClientVersion(2)
        setEGLConfigChooser(8, 8, 8, 8, 16, 0)
        setRenderer(arCoreManager.renderer.forView(this@NativeARView))
        renderMode = GLSurfaceView.RENDERMODE_CONTINUOUSLY
        onResume()
    }

    init {
        Log.i(TAG, "PATHLUME_AR REGISTRATION_AR_VIEW_CREATED id=$id")
    }

    override fun getView(): View {
        return glSurfaceView
    }

    override fun dispose() {
        Log.i(TAG, "PATHLUME_AR NATIVE_VIEW_DISPOSED viewId=$id")
        glSurfaceView.onPause()
        arCoreManager.renderer.releaseView(this)
    }
}

