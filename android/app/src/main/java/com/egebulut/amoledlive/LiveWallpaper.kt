package com.egebulut.amoledlive

import android.graphics.Point
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLExt
import android.opengl.EGLSurface
import android.opengl.GLES30
import android.os.Handler
import android.os.HandlerThread
import android.os.PowerManager
import android.os.SystemClock
import android.service.wallpaper.WallpaperService
import android.util.Log
import android.view.MotionEvent
import android.view.SurfaceHolder
import java.util.concurrent.CountDownLatch
import kotlin.math.max
import kotlin.math.min

private const val TAG = "amoled-live"
private const val SAVER_FPS = 15

/** A frame slower than this, many times over, means the shader is too heavy for this GPU. */
private const val SLOW_MS = 250

class LiveWallpaper : WallpaperService() {
    override fun onCreateEngine(): Engine = Live()

    /** Android calls the outer methods on the main thread. Everything named `gl...` stays on `thread`. */
    private inner class Live : Engine() {
        private val library = Library.of(this@LiveWallpaper)
        private val thread = HandlerThread("amoled-gl").apply { start() }
        private val gl = Handler(thread.looper)
        private val changed: () -> Unit = { gl.post { glReload() } }
        private val frame = Runnable { glFrame() }

        private var egl: Egl? = null
        private var renderer: Renderer? = null
        private var shown: Pair<String, Long>? = null
        private var visible = false
        private var last = 0L
        private var due = 0L
        private var slow = 0
        private var saver = false
        private var saverChecked = 0L
        private val touch = Touch()

        override fun onCreate(holder: SurfaceHolder) {
            super.onCreate(holder)
            setTouchEventsEnabled(true)
            library.listeners += changed
        }

        override fun onSurfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
            val surface = holder.surface
            gl.post {
                try {
                    (egl ?: Egl().also { egl = it }).attach(surface)
                    renderer?.resize(width, height)
                    size = Point(width, height)
                    glReload()
                } catch (e: RuntimeException) {
                    Log.e(TAG, "surface", e)
                }
            }
        }

        private var size = Point()

        /** The surface dies when this returns, so wait for the GL thread to let go of it. */
        override fun onSurfaceDestroyed(holder: SurfaceHolder) {
            val done = CountDownLatch(1)
            gl.post {
                gl.removeCallbacks(frame)
                egl?.detach()
                done.countDown()
            }
            done.await()
        }

        override fun onVisibilityChanged(now: Boolean) {
            gl.post {
                visible = now
                last = SystemClock.uptimeMillis()
                due = last
                gl.removeCallbacks(frame)
                if (now) glFrame()
            }
        }

        override fun onDestroy() {
            library.listeners -= changed
            gl.post {
                gl.removeCallbacks(frame)
                egl?.free()
                egl = null
                renderer = null
                thread.quitSafely()
            }
            super.onDestroy()
        }

        override fun onTouchEvent(event: MotionEvent) {
            val area = surfaceHolder.surfaceFrame
            val m = min(area.width(), area.height()).toFloat()
            val at = floatArrayOf((event.x * 2 - area.width()) / m, (area.height() - event.y * 2) / m)
            val action = event.actionMasked
            gl.post {
                when (action) {
                    MotionEvent.ACTION_DOWN -> {
                        touch.pointer = at
                        touch.click = at
                        touch.fresh = true
                        touch.down = true
                    }
                    MotionEvent.ACTION_MOVE -> touch.pointer = at
                    MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                        touch.pointer = floatArrayOf(9f, 9f)
                        touch.down = false
                    }
                }
            }
        }

        private fun glStop(why: String, e: Exception? = null) {
            Log.e(TAG, "${shown?.first}: $why", e)
            renderer?.free()
            renderer = null
            egl?.black()
        }

        /** Match the library: another wallpaper, new slider values, or nothing at all. */
        private fun glReload() {
            val egl = egl?.takeIf { it.ready } ?: return
            val id = library.applied
            try {
                val key = id?.let { it to library.packageFile(it).lastModified() }
                if (key != shown) {
                    renderer?.free()
                    renderer = null
                    slow = 0
                    shown = key
                    if (id != null) {
                        val files = library.load(id)
                        renderer = Renderer(assets, files, Manifest.of(files)).apply { resize(size.x, size.y) }
                    }
                }
                val saved = id?.let(library::saved)
                renderer?.set(saved?.optJSONObject("params") ?: org.json.JSONObject(), saved?.optInt("rows")?.takeIf { it > 0 })
                if (renderer == null) egl.black()
            } catch (e: Exception) {
                glStop("cannot load", e)
            }
            gl.removeCallbacks(frame)
            last = SystemClock.uptimeMillis()
            due = last
            glFrame()
        }

        private fun glFrame() {
            val egl = egl?.takeIf { it.ready } ?: return
            val renderer = renderer ?: return
            if (!visible) return
            val now = SystemClock.uptimeMillis()
            if (now - saverChecked > 5000) {
                saverChecked = now
                saver = getSystemService(PowerManager::class.java).isPowerSaveMode
            }
            val dt = min((now - last) / 1000f, 0.1f)
            last = now
            try {
                renderer.draw(dt, touch)
                egl.swap()
            } catch (e: RuntimeException) {
                return glStop("stopped", e)
            }
            slow = if (SystemClock.uptimeMillis() - now > SLOW_MS) slow + 1 else 0
            if (slow > 8) return glStop("too heavy for this GPU")
            // Switched off: the last frame stays and nothing runs.
            if (!library.enabled) return
            val fps = if (saver) min(renderer.manifest.fps, SAVER_FPS) else renderer.manifest.fps
            due = max(due + 1000 / fps, SystemClock.uptimeMillis())
            gl.postAtTime(frame, due)
        }
    }
}

/** An OpenGL ES 3 context that outlives the surfaces Android hands out. */
private class Egl {
    private val display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
    private val config: EGLConfig
    private val context: android.opengl.EGLContext
    private var surface: EGLSurface = EGL14.EGL_NO_SURFACE
    private var native: android.view.Surface? = null
    val ready get() = surface != EGL14.EGL_NO_SURFACE

    init {
        val version = IntArray(2)
        check(EGL14.eglInitialize(display, version, 0, version, 1)) { "EGL does not start" }
        val wanted = intArrayOf(
            EGL14.EGL_RENDERABLE_TYPE, EGLExt.EGL_OPENGL_ES3_BIT_KHR, EGL14.EGL_SURFACE_TYPE, EGL14.EGL_WINDOW_BIT,
            EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8, EGL14.EGL_NONE,
        )
        val found = arrayOfNulls<EGLConfig>(1)
        EGL14.eglChooseConfig(display, wanted, 0, found, 0, 1, IntArray(1), 0)
        config = checkNotNull(found[0]) { "no OpenGL ES 3 on this phone" }
        context = EGL14.eglCreateContext(display, config, EGL14.EGL_NO_CONTEXT, intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 3, EGL14.EGL_NONE), 0)
        check(context != EGL14.EGL_NO_CONTEXT) { "no OpenGL ES 3 context" }
    }

    fun attach(window: android.view.Surface) {
        if (ready && native === window) return
        detach()
        surface = EGL14.eglCreateWindowSurface(display, config, window, intArrayOf(EGL14.EGL_NONE), 0)
        check(ready && EGL14.eglMakeCurrent(display, surface, surface, context)) { "no surface: ${EGL14.eglGetError()}" }
        native = window
    }

    fun detach() {
        if (!ready) return
        EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
        EGL14.eglDestroySurface(display, surface)
        surface = EGL14.EGL_NO_SURFACE
        native = null
    }

    fun swap() {
        check(EGL14.eglSwapBuffers(display, surface)) { "swap: ${EGL14.eglGetError()}" }
    }

    fun black() {
        GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, 0)
        GLES30.glClearColor(0f, 0f, 0f, 1f)
        GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT)
        EGL14.eglSwapBuffers(display, surface)
    }

    fun free() {
        detach()
        EGL14.eglDestroyContext(display, context)
        EGL14.eglReleaseThread()
    }
}
