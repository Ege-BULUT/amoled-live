package com.egebulut.amoledlive

import android.app.KeyguardManager
import android.app.WallpaperManager.FLAG_LOCK
import android.app.WallpaperManager.FLAG_SYSTEM
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Point
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLExt
import android.opengl.EGLSurface
import android.opengl.GLES30
import android.os.Build
import android.os.Bundle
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

        /** By wallpaper and file time. One that failed stays here as null, so it is not tried on every frame. */
        private val ready = HashMap<Pair<String, Long>, Renderer?>()
        private var shown: Pair<String, Long>? = null
        private val renderer get() = ready[shown]
        private var visible = false
        private var last = 0L
        private var due = 0L
        private var slow = 0
        private var saver = false
        private var saverChecked = 0L
        private val touch = Touch()

        /** One engine often serves both screens, so it has to notice when the phone is unlocked. */
        private var locked = false
        private val lockChanged = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) = lock(intent.action == Intent.ACTION_SCREEN_OFF)
        }

        private fun lock(now: Boolean) {
            gl.post {
                if (locked == now) return@post
                locked = now
                if (library.shown("home") != library.shown("lock")) glReload()
            }
        }

        private fun fileOf(id: String?) = when {
            id == null || id == Library.PICTURE -> null
            id.startsWith(Library.PICTURE) -> library.keeper.file(id.drop(1))
            else -> library.packageFile(id)
        }

        /** What this engine shows now, and what it shows after the phone is locked or unlocked. */
        private fun wanted(): List<Pair<String, Long>?> {
            val flags = if (Build.VERSION.SDK_INT >= 34) wallpaperFlags else 0
            val ids = if (isPreview) listOf(library.latest ?: library.shown("home"))
            else listOf(library.shown(screenOf(flags, locked)), library.shown(screenOf(flags, !locked)))
            return ids.distinct().map { id -> fileOf(id)?.takeIf { it.exists() }?.let { id!! to it.lastModified() } }
        }

        /** The unlock animation starts here, before Android says that the phone is unlocked. */
        override fun onCommand(action: String?, x: Int, y: Int, z: Int, extras: Bundle?, resultRequested: Boolean): Bundle? {
            if (action == "android.wallpaper.keyguardgoingaway") lock(false)
            return super.onCommand(action, x, y, z, extras, resultRequested)
        }

        override fun onWallpaperFlagsChanged(which: Int) {
            gl.post { glReload() }
        }

        override fun onCreate(holder: SurfaceHolder) {
            super.onCreate(holder)
            setTouchEventsEnabled(true)
            library.listeners += changed
            registerReceiver(lockChanged, IntentFilter(Intent.ACTION_SCREEN_OFF).apply { addAction(Intent.ACTION_USER_PRESENT) })
        }

        override fun onSurfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
            val surface = holder.surface
            gl.post {
                try {
                    (egl ?: Egl().also { egl = it }).attach(surface)
                    ready.values.forEach { it?.resize(width, height) }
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
            if (now) lock(getSystemService(KeyguardManager::class.java).isKeyguardLocked)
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
            unregisterReceiver(lockChanged)
            gl.post {
                gl.removeCallbacks(frame)
                egl?.free()
                egl = null
                ready.clear()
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
            shown?.let { ready.put(it, null)?.free() }
            egl?.black()
        }

        /** Match the library: another wallpaper, new slider values, or nothing at all. */
        private fun glReload() {
            val egl = egl?.takeIf { it.ready } ?: return
            val keys = wanted()
            for (old in ready.keys - keys.toSet()) ready.remove(old)?.free()
            if (keys[0] != shown) slow = 0
            shown = keys[0]
            glLoad(keys[0])
            if (renderer == null) egl.black()
            // Loaded ahead, so that unlocking the phone does not have to wait for it.
            gl.post { if (this.egl?.ready == true && wanted() == keys) keys.drop(1).forEach(::glLoad) }
            gl.removeCallbacks(frame)
            last = SystemClock.uptimeMillis()
            due = last
            glFrame()
        }

        private fun glLoad(key: Pair<String, Long>?) {
            val id = key?.first ?: return
            val mine = id.startsWith(Library.PICTURE)
            try {
                if (key !in ready) {
                    ready[key] = null
                    val files = if (mine) ownPicture(fileOf(id)!!.readBytes()) else library.load(id)
                    ready[key] = Renderer(assets, files, Manifest.of(files), if (mine) 8192 else 2048).apply { resize(size.x, size.y) }
                }
                val saved = library.saved(id)
                ready[key]?.set(saved.optJSONObject("params") ?: org.json.JSONObject(), saved.optInt("rows").takeIf { it > 0 })
            } catch (e: Exception) {
                Log.e(TAG, "$id: cannot load", e)
                ready.put(key, null)?.free()
            }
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
            // Switched off, or a still picture: the last frame stays and nothing runs.
            if (!library.enabled || shown?.first?.startsWith(Library.PICTURE) == true) return
            val fps = if (saver) min(renderer.manifest.fps, SAVER_FPS) else renderer.manifest.fps
            due = max(due + 1000 / fps, SystemClock.uptimeMillis())
            gl.postAtTime(frame, due)
        }
    }
}

/** Which screen an engine draws. From Android 14 the lock screen can have an engine of its own. */
fun screenOf(flags: Int, locked: Boolean) = when (flags) {
    FLAG_SYSTEM -> "home"
    FLAG_LOCK -> "lock"
    else -> if (locked) "lock" else "home"
}

/** The person's own picture as a wallpaper that never moves: it fills the screen, cut at the edges. */
private fun ownPicture(bytes: ByteArray): Files = mapOf(
    "wallpaper.json" to """{"format":1,"id":"own-picture","scale":1}""".toByteArray(),
    "layer0.png" to bytes,
    "gles/pixels" to """#version 300 es
        precision highp float;
        layout(std140) uniform Host { vec4 size; };
        uniform highp sampler2D _group_0_binding_4_fs;
        out vec4 color;
        void main() {
            vec2 picture = vec2(textureSize(_group_0_binding_4_fs, 0));
            vec2 fit = picture * max(size.x / picture.x, size.y / picture.y);
            vec2 at = (gl_FragCoord.xy - 0.5 * size.xy) / fit;
            color = vec4(texture(_group_0_binding_4_fs, vec2(0.5 + at.x, 0.5 - at.y)).rgb, 1.0);
        }""".toByteArray(),
)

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
