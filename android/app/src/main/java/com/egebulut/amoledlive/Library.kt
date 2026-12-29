package com.egebulut.amoledlive

import android.content.Context
import android.os.SystemClock
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.URL
import java.util.concurrent.CopyOnWriteArraySet
import java.util.concurrent.ExecutionException
import java.util.concurrent.FutureTask
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import kotlin.concurrent.thread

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
    /** The last one picked here: Android's preview shows it before it is on any screen. */
    val latest: String? get() = config.optString("latest").ifEmpty { null }?.takeIf { packageFile(it).exists() }
    val backup: JSONObject? get() = config.optJSONObject("backup")?.let { JSONObject(it.toString()) }
    val keeper = Backup(app, this)

    /** "home" or "lock": a wallpaper of its own, or null when it shows the common one. */
    fun own(screen: String): String? = config.optJSONObject("own")?.optString(screen)?.ifEmpty { null }

    /** What a screen shows: a wallpaper, or the person's own picture as "*home" or "*lock". */
    fun shown(screen: String): String? {
        val picture = if (screen == "lock" && keeper.file("lock").exists()) "lock" else "home"
        val chosen = own(screen) ?: applied
        if (chosen != null && chosen != PICTURE) return chosen
        // Without a backup there is no picture to show, and the other screen's wallpaper beats black.
        return if (keeper.file(picture).exists()) PICTURE + picture
        else listOf(own("home"), own("lock"), applied).firstOrNull { it != null && it != PICTURE }
    }

    fun setOwn(c: JSONObject, screen: String, id: String?) {
        require(screen == "home" || screen == "lock") { "no such screen" }
        c.put("own", (c.optJSONObject("own") ?: JSONObject()).put(screen, id.orEmpty()))
    }
    val enabled get() = config.optBoolean("enabled", true)
    fun saved(id: String): JSONObject = config.optJSONObject("saved")?.optJSONObject(id) ?: JSONObject()

    fun packageFile(id: String) = File(packages, "$id.amoled")
    fun posterFile(id: String) = File(packages, "$id.jpg")
    fun load(id: String): Files = Package.unpack(packageFile(id).readBytes())

    /** True when Android shows our service, not only when the user picked something here. */
    fun isActive() = keeper.homeIsOurs() || keeper.lockIsOurs()

    /** Copy, change, write, swap: readers never see half a change. */
    @Synchronized
    fun edit(change: (JSONObject) -> Unit) {
        val next = JSONObject(config.toString()).also(change)
        write(configFile, next.toString().toByteArray())
        config = next
        listeners.forEach { it() }
    }

    fun write(file: File, bytes: ByteArray) {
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
        val chosen = applied ?: own("home") ?: own("lock")
        val size = app.resources.displayMetrics.let { listOf(minOf(it.widthPixels, it.heightPixels), maxOf(it.widthPixels, it.heightPixels)) }
        val screens = listOf("home" to keeper.homeIsOurs(), "lock" to keeper.lockIsOurs()).mapIndexed { i, (name, on) ->
            JSONObject().put("name", name).put("size", JSONArray(size)).put("own", own(name) ?: JSONObject.NULL).put("on", on)
                .put("rect", JSONArray(listOf(i * size[0] * 3 / 2, 0, size[0], size[1])))
        }
        return JSONObject()
            .put("auto_update", config.optBoolean("auto_update", true))
            .put("welcomed", config.optBoolean("welcomed"))
            .put("version", BuildConfig.VERSION_NAME)
            .put("screens", JSONArray(screens))
            .put("backup", keeper.state())
            .put("installed", JSONArray(installed))
            .put("favorites", config.optJSONArray("favorites") ?: JSONArray())
            .put("saved", config.optJSONObject("saved") ?: JSONObject())
            .put("applied", applied ?: JSONObject.NULL)
            .put("enabled", enabled && chosen != null && isActive())
    }

    // --- the gallery

    /** From the gallery, or else the copy inside the app: a phone may be offline on the first day. */
    fun fetch(path: String, limit: Int): ByteArray = try {
        download(path, limit)
    } catch (e: IOException) {
        bundled(path) ?: throw e
    }

    /** The small pictures, still (s) and moving (t), stay on the phone, so a start downloads only new ones. */
    fun picture(kind: String, id: String, version: String): ByteArray {
        require(Regex("[0-9a-f]{16}").matches(version)) { "not found" }
        val folder = File(app.cacheDir, "pictures")
        val kept = File(folder, "$kind-$id.$version")
        if (kept.exists()) return kept.readBytes()
        val bytes = fetch("$kind/$id.avif", 1 shl 20)
        folder.listFiles { f -> f.nameWithoutExtension == "$kind-$id" }.orEmpty().forEach { it.delete() }
        write(kept, bytes)
        return bytes
    }

    private fun bundled(path: String) = runCatching { app.assets.open("gallery/$path").use { it.readBytes() } }.getOrNull()

    /** After a dead connection the copy inside the app answers at once until this time. */
    @Volatile
    private var retryAt = 0L

    private fun download(path: String, limit: Int) = get("${BuildConfig.GALLERY}/$path", limit)

    fun get(url: String, limit: Int): ByteArray {
        if (SystemClock.elapsedRealtime() < retryAt) throw IOException("the gallery cannot be reached")
        val connection = URL(url).openConnection() as HttpURLConnection
        connection.connectTimeout = 3_000
        connection.readTimeout = 15_000
        // Android tries every address of the host in turn, each with its own timeout. This limits the sum.
        val connect = FutureTask<Unit> { connection.connect() }
        thread(isDaemon = true) { connect.run() }
        try {
            try {
                connect.get(8, TimeUnit.SECONDS)
            } catch (_: TimeoutException) {
                throw SocketTimeoutException("the gallery cannot be reached")
            } catch (e: ExecutionException) {
                throw e.cause ?: e
            }
            if (connection.responseCode != 200) throw IOException("$url: HTTP ${connection.responseCode}")
            return connection.inputStream.use { Package.read(it, limit) }
        } catch (e: SocketTimeoutException) {
            retryAt = SystemClock.elapsedRealtime() + 60_000
            throw e
        } finally {
            connection.disconnect()
        }
    }

    /** Download and verify the index. Refuses one that is older than the last one seen. */
    @Synchronized
    fun index(): ByteArray = try {
        fun online(past: String) = accept(download("index.json$past", Package.MAX_UNPACKED), download("index.sig$past", 1024))
        try {
            online("")
        } catch (_: IllegalStateException) {
            // A cache on the way can pair a new index with an old signature. Ask past it once.
            online("?${System.currentTimeMillis()}")
        }
    } catch (e: Exception) {
        // Not remembered as seen: a public index made shortly before this app is fine too.
        val (bytes, signature) = bundled("index.json") to bundled("index.sig")
        if (bytes == null || signature == null) throw e
        accept(bytes, signature, remember = false)
    }

    fun verify(bytes: ByteArray, signature: ByteArray) {
        val key = app.assets.open("trusted.pub").use { Base64.decode(it.readBytes(), Base64.DEFAULT) }
        check(Package.verify(key, bytes, Base64.decode(signature, Base64.DEFAULT))) { "the signature is not valid, refusing to use this data" }
    }

    private fun accept(bytes: ByteArray, text: ByteArray, remember: Boolean = true): ByteArray {
        verify(bytes, text)
        val issued = JSONObject(String(bytes)).getLong("issued")
        val seen = config.optLong("issued")
        check(issued >= seen) { "the gallery sent an index older than one already seen, refusing it" }
        if (remember && issued > seen) edit { it.put("issued", issued) }
        return bytes
    }

    fun download(id: String): ByteArray {
        val all = JSONObject(String(index())).getJSONArray("wallpapers")
        val entry = (0 until all.length()).map(all::getJSONObject).find { it.getJSONObject("manifest").getString("id") == id }
        checkNotNull(entry) { "no wallpaper called '$id'" }
        val sha256 = entry.getString("sha256")
        bundled("p/$id.amoled")?.let { if (Package.sha256(it) == sha256) return it }
        val bytes = download("p/$id.amoled", Package.MAX_PACKED)
        check(Package.sha256(bytes) == sha256) { "the package does not match the signed index, refusing it" }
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
        edit { c ->
            if (applied == id) c.remove("applied")
            for (screen in listOf("home", "lock")) if (own(screen) == id) setOwn(c, screen, null)
        }
    }

    /** `input` says where the wallpaper was before it was deleted. */
    fun restore(id: String, input: JSONObject) {
        move(trash, packages, id)
        edit { c ->
            if (input.optBoolean("all")) c.put("applied", id)
            val screens = input.optJSONArray("screens") ?: JSONArray()
            for (i in 0 until screens.length()) setOwn(c, screens.getString(i), id)
        }
    }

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
        /** Stands for the person's own picture. No wallpaper can have this id. */
        const val PICTURE = "*"

        @Volatile
        private var one: Library? = null
        fun of(context: Context) = one ?: synchronized(this) { one ?: Library(context.applicationContext).also { one = it } }
    }
}
