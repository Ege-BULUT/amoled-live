package com.egebulut.amoledlive

import com.google.crypto.tink.subtle.Ed25519Verify
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.GeneralSecurityException
import java.security.MessageDigest
import java.util.zip.Deflater
import java.util.zip.DeflaterOutputStream
import java.util.zip.Inflater
import java.util.zip.InflaterInputStream

typealias Files = Map<String, ByteArray>

/** The `.amoled` container and the signed index. Same rules as player/src/pack.rs. */
object Package {
    const val MAX_PACKED = 8 shl 20
    const val MAX_UNPACKED = 32 shl 20
    private val MAGIC = "AMOLED1\n".toByteArray()
    private const val HEAD = 8 + 32

    // Names come from a fixed list, so a package cannot carry anything else.
    // Unlike the desktop, a phone has no shader compiler of its own: it runs the
    // compiled `gles/` code, which the signed index vouches for.
    private val NAMES = setOf(
        "wallpaper.json", "shader.glsl", "state.glsl", "common.glsl", "art.txt", "media.bin",
        "layer0.png", "layer1.png", "layer2.png", "layer3.png",
        "gles/glyph", "gles/glow", "gles/cells", "gles/pixels", "gles/convert", "gles/state",
    )

    fun digest(bytes: ByteArray, from: Int = 0): ByteArray =
        MessageDigest.getInstance("SHA-256").apply { update(bytes, from, bytes.size - from) }.digest()

    fun sha256(bytes: ByteArray) = digest(bytes).joinToString("") { "%02x".format(it) }

    fun unpack(bytes: ByteArray): Files {
        require(bytes.size in HEAD + 1..MAX_PACKED && bytes.copyOf(MAGIC.size).contentEquals(MAGIC)) { "not an .amoled package" }
        require(digest(bytes, HEAD).contentEquals(bytes.copyOfRange(MAGIC.size, HEAD))) { "the package is damaged" }
        val raw = ByteBuffer.wrap(inflate(bytes, HEAD, MAX_UNPACKED)).order(ByteOrder.LITTLE_ENDIAN)
        val files = LinkedHashMap<String, ByteArray>()
        fun take(size: Int): ByteArray {
            require(size in 0..raw.remaining()) { "the package is cut short" }
            return ByteArray(size).also(raw::get)
        }
        while (raw.hasRemaining()) {
            val name = String(take(raw.get().toInt() and 255))
            require(raw.remaining() >= 4) { "the package is cut short" }
            val data = take(raw.getInt())
            require(name in NAMES) { "unexpected file '$name'" }
            require(files.put(name, data) == null) { "a file appears twice" }
        }
        return files
    }

    fun pack(files: Files): ByteArray {
        val body = ByteArrayOutputStream()
        DeflaterOutputStream(body, Deflater(Deflater.BEST_COMPRESSION, true)).use { out ->
            for ((name, data) in files) {
                out.write(name.length)
                out.write(name.toByteArray())
                out.write(ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(data.size).array())
                out.write(data)
            }
        }
        val bytes = body.toByteArray()
        return MAGIC + digest(bytes) + bytes
    }

    /** Raw deflate. The limit stops a small file from unpacking into gigabytes. */
    fun inflate(bytes: ByteArray, from: Int, limit: Int): ByteArray =
        InflaterInputStream(bytes.inputStream(from, bytes.size - from), Inflater(true)).use { read(it, limit) }

    fun read(input: InputStream, limit: Int): ByteArray {
        val out = ByteArrayOutputStream()
        val buffer = ByteArray(16 shl 10)
        while (true) {
            val n = input.read(buffer)
            if (n < 0) return out.toByteArray()
            require(out.size() + n <= limit) { "larger than ${limit shr 20} MB" }
            out.write(buffer, 0, n)
        }
    }

    fun verify(key: ByteArray, data: ByteArray, signature: ByteArray) = try {
        Ed25519Verify(key).verify(signature, data)
        true
    } catch (_: GeneralSecurityException) {
        false
    }
}

/** The parts of wallpaper.json that the renderer and the sliders need. */
class Manifest(val json: JSONObject) {
    class Param(json: JSONObject) {
        val name: String = json.getString("name")
        private val type = json.getString("type")
        val default: Any = json.get("default")
        private val min = json.optDouble("min")
        private val max = json.optDouble("max")

        /** One uniform slot. Refuses values the author did not allow. */
        fun pack(value: Any): FloatArray = when (type) {
            "float" -> {
                val v = (value as? Number)?.toDouble()
                require(v != null && v in min..max) { "$name: expected $min..$max, got $value" }
                floatArrayOf(v.toFloat(), 0f, 0f, 0f)
            }
            "bool" -> {
                require(value is Boolean) { "$name: expected true or false, got $value" }
                floatArrayOf(if (value) 1f else 0f, 0f, 0f, 0f)
            }
            "color" -> {
                val hex = (value as? String)?.takeIf { COLOR.matches(it) }
                val rgb = requireNotNull(hex) { "$name: expected #rrggbb, got $value" }.drop(1).toInt(16)
                floatArrayOf((rgb shr 16) / 255f, (rgb shr 8 and 255) / 255f, (rgb and 255) / 255f, 1f)
            }
            else -> throw IllegalArgumentException("$name: unknown type $type")
        }
    }

    val id: String = json.getString("id")
    val cells = json.optString("draws") == "cells"
    val rows: Int? = if (json.isNull("rows")) null else json.getInt("rows")
    val fps = json.optInt("fps", 30)
    val scale = json.optDouble("scale", 0.75).toFloat()
    val paper = json.optDouble("paper", 0.0).toFloat()
    val params: List<Param> = json.optJSONArray("params").let { a -> List(a?.length() ?: 0) { Param(a!!.getJSONObject(it)) } }

    init {
        require(json.getInt("format") == 1) { "this wallpaper needs a newer app" }
        require(isSlug(id) && fps in 1..60 && scale in 0.25f..1f && params.size <= 16 && okRows(rows)) { "bad wallpaper.json" }
        require(!cells || rows != null) { "a wallpaper that draws cells needs rows" }
        params.forEach { it.pack(it.default) }
    }

    /** Uniform values with the user's changes on top. Unknown names are ignored. */
    fun uniforms(changes: JSONObject) = params.map { it.pack(changes.opt(it.name) ?: it.default) }

    companion object {
        private val COLOR = Regex("#[0-9a-fA-F]{6}")
        private val SLUG = Regex("[a-z0-9]+(-[a-z0-9]+)*")
        fun isSlug(s: String) = s.length in 3..48 && SLUG.matches(s)
        fun okRows(rows: Int?) = rows == null || rows in 24..200
        fun of(files: Files) = Manifest(JSONObject(String(requireNotNull(files["wallpaper.json"]) { "wallpaper.json is missing" })))
    }
}
