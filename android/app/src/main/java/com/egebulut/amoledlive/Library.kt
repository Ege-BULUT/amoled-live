package com.egebulut.amoledlive

import android.app.WallpaperManager
import android.content.Context
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.CopyOnWriteArraySet

/**
 * Everything on this phone: installed packages, favorites, slider positions and what is
 * applied. The page and the wallpaper service run in one process and share this object.
 */
class Library private constructor(private val app: Context) {
    private val packages = File(app.filesDir, "library")
    private val trash = File(app.filesDir, "trash")
    private val configFile = File(app.filesDir, "config.json")

    /** Called after every change, on whatever thread made it. */
    val listeners = CopyOnWriteArraySet<() -> Unit>()

    @Volatile
    private var config = runCatching { JSONObject(configFile.readText()) }.getOrDefault(JSONObject())

    val applied: String? get() = config.optString("applied").ifEmpty { null }
    val enabled get() = config.optBoolean("enabled", true)
    fun saved(id: String): JSONObject = config.optJSONObject("saved")?.optJSONObject(id) ?: JSONObject()

    fun packageFile(id: String) = File(packages, "$id.amoled")
    fun posterFile(id: String) = File(packages, "$id.jpg")
    fun load(id: String): Files = Package.unpack(packageFile(id).readBytes())

    /** True when Android shows our service, not only when the user picked something here. */
    fun isActive() = WallpaperManager.getInstance(app).wallpaperInfo?.packageName == app.packageName

    /** Copy, change, write, swap: readers never see half a change. */
    @Synchronized
    fun edit(change: (JSONObject) -> Unit) {
        val next = JSONObject(config.toString()).also(change)
        write(configFile, next.toString().toByteArray())
        config = next
        listeners.forEach { it() }
    }

    private fun write(file: File, bytes: ByteArray) {
        file.parentFile!!.mkdirs()
        val temporary = File(file.path + ".new")
        temporary.writeBytes(bytes)
        check(temporary.renameTo(file)) { "cannot write ${file.name}" }
    }

    fun state(): JSONObject {
        val installed = packages.listFiles { f -> f.extension == "amoled" }.orEmpty().mapNotNull { file ->
            runCatching {
                JSONObject().put("manifest", Manifest.of(Package.unpack(file.readBytes())).json).put("installed", file.lastModified() / 1000)
            }.getOrNull()
        }
        return JSONObject()
            .put("installed", JSONArray(installed))
            .put("favorites", config.optJSONArray("favorites") ?: JSONArray())
            .put("saved", config.optJSONObject("saved") ?: JSONObject())
            .put("applied", applied ?: JSONObject.NULL)
            .put("enabled", enabled && applied != null && isActive())
    }

    // --- the gallery

    fun fetch(path: String, limit: Int): ByteArray {
        val connection = URL("${BuildConfig.GALLERY}/$path").openConnection() as HttpURLConnection
        connection.connectTimeout = 15_000
        connection.readTimeout = 30_000
        try {
            check(connection.responseCode == 200) { "$path: HTTP ${connection.responseCode}" }
            return connection.inputStream.use { Package.read(it, limit) }
        } finally {
            connection.disconnect()
        }
    }

    /** Download and verify the index. Refuses one that is older than the last one seen. */
    @Synchronized
    fun index(): ByteArray {
        val bytes = fetch("index.json", Package.MAX_UNPACKED)
        val signature = Base64.decode(fetch("index.sig", 1024), Base64.DEFAULT)
        val key = app.assets.open("trusted.pub").use { Base64.decode(it.readBytes(), Base64.DEFAULT) }
        check(Package.verify(key, bytes, signature)) { "the signature is not valid, refusing to use this data" }
        val issued = JSONObject(String(bytes)).getLong("issued")
        val seen = config.optLong("issued")
        check(issued >= seen) { "the gallery sent an index older than one already seen, refusing it" }
        if (issued > seen) edit { it.put("issued", issued) }
        return bytes
    }

    fun download(id: String): ByteArray {
        val all = JSONObject(String(index())).getJSONArray("wallpapers")
        val entry = (0 until all.length()).map(all::getJSONObject).find { it.getJSONObject("manifest").getString("id") == id }
        checkNotNull(entry) { "no wallpaper called '$id'" }
        val bytes = fetch("p/$id.amoled", Package.MAX_PACKED)
        check(Package.sha256(bytes) == entry.getString("sha256")) { "the package does not match the signed index, refusing it" }
        return bytes
    }

    fun install(id: String) {
        val bytes = download(id)
        check(Manifest.of(Package.unpack(bytes)).id == id) { "the package carries a different id" }
        // The poster is only a picture. Without it the app still works.
        runCatching { write(posterFile(id), fetch("t/$id.jpg", 4 shl 20)) }
        write(packageFile(id), bytes)
        listeners.forEach { it() }
    }

    // --- local changes

    fun delete(id: String) {
        move(packages, trash, id)
        if (applied == id) edit { it.remove("applied") }
    }

    fun restore(id: String) = move(trash, packages, id)

    /** Moved, not erased, so the page can offer an undo. */
    private fun move(from: File, to: File, id: String) {
        to.mkdirs()
        check(File(from, "$id.amoled").renameTo(File(to, "$id.amoled"))) { "'$id' is not there" }
        File(from, "$id.jpg").renameTo(File(to, "$id.jpg"))
    }

    /** The compiled code reads sliders as uniforms, so new defaults need no compiler. */
    fun remix(from: String, id: String, input: JSONObject) {
        check(!packageFile(id).exists()) { "'$id' is already in your library" }
        if (!packageFile(from).exists()) install(from)
        val files = LinkedHashMap(load(from))
        val m = Manifest.of(files).json
        m.put("remixOf", from).put("id", id)
        for (field in listOf("title" to 60, "author" to 40)) {
            val text = input.optString(field.first).trim()
            require(text.isNotEmpty() && text.length <= field.second && text.none(Char::isISOControl)) { "${field.first} must be 1-${field.second} characters" }
            m.put(field.first, text)
        }
        val chosen = input.optJSONObject("params") ?: JSONObject()
        val params = m.optJSONArray("params") ?: JSONArray()
        for (i in 0 until params.length()) {
            val p = params.getJSONObject(i)
            chosen.opt(p.getString("name"))?.let { p.put("default", it) }
        }
        if (!input.isNull("rows")) m.put("rows", input.getInt("rows"))
        files["wallpaper.json"] = Manifest(m).json.toString(2).toByteArray()
        // ponytail: shows the parent's poster until there is an offscreen renderer here.
        runCatching { posterFile(from).copyTo(posterFile(id), overwrite = true) }
        write(packageFile(id), Package.pack(files))
    }

    companion object {
        @Volatile
        private var one: Library? = null
        fun of(context: Context) = one ?: synchronized(this) { one ?: Library(context.applicationContext).also { one = it } }
    }
}
