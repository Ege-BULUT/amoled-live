package com.egebulut.amoledlive

import android.content.res.AssetManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.opengl.GLES30.*
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.Calendar
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

private const val MEMORY = 64
private const val VERTEX = """#version 300 es
void main() { gl_Position = vec4(vec2(gl_VertexID & 1, gl_VertexID >> 1) * 4.0 - 1.0, 0.0, 1.0); }"""

class Touch {
    var pointer = floatArrayOf(9f, 9f)
    var click = floatArrayOf(0f, 0f)
    var down = false
    var clickAge = 1e6f

    /** Shaders notice a click as `u_click_age < u_dt`, so exactly one frame has to see an age of zero. */
    var fresh = false
}

/** Draws one wallpaper with OpenGL ES 3. A port of site/engine.js; every call needs the GL thread. */
class Renderer(assets: AssetManager, private val files: Files, val manifest: Manifest, largest: Int = 2048) {
    private class Target(val w: Int, val h: Int, val texture: Int, val frame: Int)

    private class Media(val w: Int, val h: Int, val count: Int, val fps: Int, private val frames: ByteBuffer) {
        var shown = 0
        fun frame(i: Int): ByteBuffer = frames.apply { limit((i + 1) * w * h * 2).position(i * w * h * 2) }
    }

    private val data = ByteBuffer.allocateDirect(84 * 4).order(ByteOrder.nativeOrder()).asFloatBuffer()
    private val textures = ArrayList<Int>()
    private val programs = HashMap<String, Int>()
    private val uniforms = IntArray(1).also { glGenBuffers(1, it, 0) }[0]
    private val font: Int
    private val art: Int
    private val picture: Int
    private val media: Media?
    private val layers: Int
    private val memory: Array<Target>?
    private var current = 0
    private var grid: Target? = null
    private var glow: Target? = null
    private var small: Target? = null
    private var rows: Int? = null
    private var width = 0
    private var height = 0
    private var time = 1f // past the fade-in: a wallpaper that is switched off shows one still frame, not black

    init {
        glPixelStorei(GL_UNPACK_ALIGNMENT, 1)
        val atlas = pixels(requireNotNull(assets.open("font.png").use { BitmapFactory.decodeStream(it, null, raw()) }))
        val ink = buffer(atlas.bytes.capacity() / 4).apply { for (i in 0 until capacity()) put(i, atlas.bytes.get(i * 4)) }
        font = texture(atlas.w, atlas.h, GL_LINEAR, GL_R8, GL_RED, GL_UNSIGNED_BYTE, ink)

        val lines = String(files["art.txt"] ?: byteArrayOf(32)).lines().let { if (it.size > 1 && it.last().isEmpty()) it.dropLast(1) else it }
        val columns = max(1, lines.maxOf { it.length })
        val codes = buffer(columns * lines.size)
        lines.forEach { line -> for (x in 0 until columns) codes.put((line.getOrNull(x) ?: ' ').code.toByte()) }
        art = texture(columns, lines.size, GL_NEAREST, GL_R8, GL_RED, GL_UNSIGNED_BYTE, codes.rewound())

        val images = (0..3).mapNotNull { files["layer$it.png"] }.map { decodeLayer(it, largest) }
        layers = images.size
        media = files["media.bin"]?.let(::decodeMedia)
        picture = when {
            images.isNotEmpty() -> {
                val (w, h) = images[0].w to images[0].h
                require(images.all { it.w == w && it.h == h }) { "all layers must have the same size" }
                texture(w, h * layers, GL_LINEAR, GL_RGBA8, GL_RGBA, GL_UNSIGNED_BYTE, null).also {
                    images.forEachIndexed { i, p -> glTexSubImage2D(GL_TEXTURE_2D, 0, 0, i * h, w, h, GL_RGBA, GL_UNSIGNED_BYTE, p.bytes) }
                }
            }
            media != null -> texture(media.w, media.h, GL_LINEAR, GL_RGB565, GL_RGB, GL_UNSIGNED_SHORT_5_6_5, media.frame(0))
            else -> texture(1, 1, GL_LINEAR, GL_RGBA8, GL_RGBA, GL_UNSIGNED_BYTE, buffer(4).apply { put(3, -1) })
        }
        memory = if ("gles/state" in files) Array(2) { memoryTarget() } else null
        check(glGetError() == GL_NO_ERROR) { "the GPU refused a texture" }
    }

    /** `changes`: slider values by name. `ascii`: canvas size, null keeps the author's choice. */
    fun set(changes: org.json.JSONObject, ascii: Int?) {
        manifest.uniforms(changes).forEachIndexed { i, v -> v.forEachIndexed { j, f -> data.put(20 + i * 4 + j, f) } }
        rows = ascii ?: manifest.rows
        layout()
    }

    fun resize(w: Int, h: Int) {
        width = w
        height = h
        layout()
    }

    private fun layout() {
        if (width == 0) return
        val rows = rows
        // Android lets no app shrink a wallpaper's surface (setFixedSize throws), so pixel
        // wallpapers draw into a smaller texture and the GPU stretches that over the screen.
        val shrink = rows == null && manifest.scale < 1f
        small = fit(small, if (shrink) (width * manifest.scale).roundToInt() else 0, (height * manifest.scale).roundToInt())
        if (rows == null) return
        // Whole, even cell heights keep every character identical.
        val ch = max((min(width, height).toFloat() / rows / 2).roundToInt() * 2, 4)
        val cw = ch / 2
        val across = ceil(width / cw.toFloat()).toInt()
        val down = ceil(height / ch.toFloat()).toInt()
        val values = floatArrayOf((width - across * cw) / 2f, (height - down * ch) / 2f, cw.toFloat(), ch.toFloat())
        values.forEachIndexed { i, v -> data.put(12 + i, v) }
        grid = fit(grid, across, down)
        glow = fit(glow, if ("gles/glow" in files) (across + 1) / 2 else 0, down)
    }

    /** The same target if the size still fits, a new one if not, none for a width of zero. */
    private fun fit(old: Target?, w: Int, h: Int): Target? {
        if (old != null && old.w == w && old.h == h) return old
        old?.let(::drop)
        return if (w == 0) null else target(w, h, GL_RGBA8, GL_RGBA, GL_UNSIGNED_BYTE, GL_LINEAR)
    }

    fun draw(dt: Float, touch: Touch) {
        time = (time + dt) % 4096f
        touch.clickAge = if (touch.fresh) 0f else min(touch.clickAge + dt, 1e6f)
        if (dt > 0f) touch.fresh = false
        val now = Calendar.getInstance()
        val day = (now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)) / 1440f
        val host = floatArrayOf(
            (small?.w ?: width).toFloat(), (small?.h ?: height).toFloat(), time, day,
            touch.pointer[0], touch.pointer[1], if (touch.down) 1f else 0f, 1f,
            touch.click[0], touch.click[1], touch.clickAge, dt,
        )
        host.forEachIndexed { i, v -> data.put(i, v) }
        data.put(16, layers.toFloat())
        data.put(17, manifest.paper)
        data.position(0)
        glBindBuffer(GL_UNIFORM_BUFFER, uniforms)
        glBufferData(GL_UNIFORM_BUFFER, 84 * 4, data, GL_DYNAMIC_DRAW)
        glBindBufferBase(GL_UNIFORM_BUFFER, 0, uniforms)
        media?.let { m ->
            val i = (time * m.fps).toInt() % m.count
            if (i != m.shown) {
                m.shown = i
                glActiveTexture(GL_TEXTURE3)
                glBindTexture(GL_TEXTURE_2D, picture)
                glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, m.w, m.h, GL_RGB, GL_UNSIGNED_SHORT_5_6_5, m.frame(i))
            }
        }
        memory?.let { m ->
            pass("state", m[1 - current], m[current].texture, art)
            current = 1 - current
        }
        val past = memory?.get(current)?.texture ?: 0
        val cells = grid
        if (rows != null && cells != null) {
            pass(if (manifest.cells) "cells" else "convert", cells, past, art)
            glow?.let { pass("glow", it, 0, font, cells.texture) }
            pass("glyph", null, cells.texture, font, glow?.texture ?: picture)
        } else {
            pass("pixels", small, past, art)
            small?.let {
                glBindFramebuffer(GL_DRAW_FRAMEBUFFER, 0)
                glBlitFramebuffer(0, 0, it.w, it.h, 0, 0, width, height, GL_COLOR_BUFFER_BIT, GL_LINEAR)
            }
        }
    }

    private fun pass(name: String, target: Target?, a: Int, b: Int, c: Int = picture) {
        val program = programs.getOrPut(name) { program(name) }
        glBindFramebuffer(GL_FRAMEBUFFER, target?.frame ?: 0)
        glViewport(0, 0, target?.w ?: width, target?.h ?: height)
        // Every pixel is overwritten: tell tile based GPUs not to load the old ones.
        glInvalidateFramebuffer(GL_FRAMEBUFFER, 1, intArrayOf(if (target == null) GL_COLOR else GL_COLOR_ATTACHMENT0), 0)
        glUseProgram(program)
        intArrayOf(a, b, 0, c).forEachIndexed { i, t ->
            glActiveTexture(GL_TEXTURE0 + i)
            glBindTexture(GL_TEXTURE_2D, t)
        }
        glDrawArrays(GL_TRIANGLES, 0, 3)
    }

    private fun program(name: String): Int {
        val program = glCreateProgram()
        val code = String(requireNotNull(files["gles/$name"]) { "gles/$name is missing" })
        var log = ""
        for ((type, source) in listOf(GL_VERTEX_SHADER to VERTEX, GL_FRAGMENT_SHADER to code)) {
            val shader = glCreateShader(type)
            glShaderSource(shader, source)
            glCompileShader(shader)
            log += glGetShaderInfoLog(shader)
            glAttachShader(program, shader)
            glDeleteShader(shader)
        }
        glLinkProgram(program)
        val linked = IntArray(1).also { glGetProgramiv(program, GL_LINK_STATUS, it, 0) }[0]
        check(linked == GL_TRUE) { "$name: ${log.ifBlank { glGetProgramInfoLog(program) }}" }
        val blocks = IntArray(1).also { glGetProgramiv(program, GL_ACTIVE_UNIFORM_BLOCKS, it, 0) }[0]
        if (blocks > 0) glUniformBlockBinding(program, 0, 0)
        glUseProgram(program)
        for ((binding, unit) in listOf(1 to 0, 2 to 1, 4 to 3)) {
            val at = glGetUniformLocation(program, "_group_0_binding_${binding}_fs")
            if (at >= 0) glUniform1i(at, unit)
        }
        return program
    }

    private fun texture(w: Int, h: Int, filter: Int, internal: Int, format: Int, type: Int, source: ByteBuffer?): Int {
        val t = IntArray(1).also { glGenTextures(1, it, 0) }[0]
        textures += t
        glActiveTexture(GL_TEXTURE0)
        glBindTexture(GL_TEXTURE_2D, t)
        glTexImage2D(GL_TEXTURE_2D, 0, internal, w, h, 0, format, type, source)
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, filter)
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, filter)
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE)
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE)
        return t
    }

    /** Zeroed, because memory starts from zero. */
    private fun target(w: Int, h: Int, internal: Int, format: Int, type: Int, filter: Int = GL_NEAREST): Target {
        val texture = texture(w, h, filter, internal, format, type, null)
        val frame = IntArray(1).also { glGenFramebuffers(1, it, 0) }[0]
        glBindFramebuffer(GL_FRAMEBUFFER, frame)
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, texture, 0)
        glClearColor(0f, 0f, 0f, 0f)
        glClear(GL_COLOR_BUFFER_BIT)
        return Target(w, h, texture, frame)
    }

    private fun memoryTarget(): Target {
        val full = target(MEMORY, MEMORY, GL_RGBA32F, GL_RGBA, GL_FLOAT)
        if (glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE) return full
        // Older GPUs draw only to half floats.
        drop(full)
        while (glGetError() != GL_NO_ERROR) Unit
        return target(MEMORY, MEMORY, GL_RGBA16F, GL_RGBA, GL_HALF_FLOAT).also {
            check(glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE) { "this GPU cannot keep a wallpaper's memory" }
        }
    }

    private fun drop(t: Target) {
        textures -= t.texture
        glDeleteTextures(1, intArrayOf(t.texture), 0)
        glDeleteFramebuffers(1, intArrayOf(t.frame), 0)
    }

    fun free() {
        programs.values.forEach(::glDeleteProgram)
        memory?.forEach(::drop)
        grid?.let(::drop)
        glow?.let(::drop)
        small?.let(::drop)
        glDeleteTextures(textures.size, textures.toIntArray(), 0)
        glDeleteBuffers(1, intArrayOf(uniforms), 0)
    }

    // --- pictures

    private class Pixels(val w: Int, val h: Int, val bytes: ByteBuffer)

    private fun buffer(size: Int): ByteBuffer = ByteBuffer.allocateDirect(size).order(ByteOrder.nativeOrder())
    private fun ByteBuffer.rewound() = apply { rewind() }
    private fun raw() = BitmapFactory.Options().apply {
        inPremultiplied = false
        inScaled = false
        inPreferredConfig = Bitmap.Config.ARGB_8888
    }

    private fun pixels(bitmap: Bitmap): Pixels {
        val bytes = buffer(bitmap.width * bitmap.height * 4)
        bitmap.copyPixelsToBuffer(bytes)
        return Pixels(bitmap.width, bitmap.height, bytes.rewound()).also { bitmap.recycle() }
    }

    private fun decodeLayer(png: ByteArray, limit: Int): Pixels {
        val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(png, 0, png.size, size)
        require(size.outWidth in 1..limit && size.outHeight in 1..limit) { "a picture is at most $limit x $limit" }
        return pixels(requireNotNull(BitmapFactory.decodeByteArray(png, 0, png.size, raw())) { "a layer is not a PNG" })
    }

    private fun decodeMedia(bytes: ByteArray): Media {
        require(bytes.size > 12 && String(bytes, 0, 4) == "AMED") { "media.bin: not a media file" }
        val head = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
        val (w, h, count, fps) = listOf(4, 6, 8, 10).map { head.getShort(it).toInt() and 0xffff }
        val frame = w * h * 2
        require(w in 1..1024 && h in 1..1024 && fps <= 60 && count > 0 && frame.toLong() * count <= 24 shl 20) { "media.bin: bad size" }
        val raw = Package.inflate(bytes, 12, frame * count)
        require(raw.size == frame * count) { "media.bin: length does not match the header" }
        for (i in frame until raw.size) raw[i] = (raw[i].toInt() xor raw[i - frame].toInt()).toByte()
        // RGB565 is stored little endian, which is what every Android GPU reads.
        return Media(w, h, count, fps, buffer(raw.size).put(raw).rewound())
    }
}
