package com.egebulut.amoledlive

import android.Manifest.permission.READ_EXTERNAL_STORAGE
import android.app.WallpaperManager
import android.app.WallpaperManager.FLAG_LOCK
import android.app.WallpaperManager.FLAG_SYSTEM
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.os.Build
import android.os.Environment
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import android.util.Log
import org.json.JSONObject
import java.io.File
import java.io.InputStream

/**
 * The person's own wallpaper. Android forgets a picture as soon as a live wallpaper replaces it,
 * so it is copied first and can be put back later.
 */
class Backup(private val app: Context, private val library: Library) {
    private val manager = WallpaperManager.getInstance(app)
    private val folder = File(app.filesDir, "backup")

    /** "home" or "lock". The lock screen has no file of its own while it repeats the home screen. */
    fun file(screen: String) = File(folder, screen)

    private fun ours(which: Int) =
        (if (Build.VERSION.SDK_INT >= 34) manager.getWallpaperInfo(which) else manager.wallpaperInfo)?.packageName == app.packageName

    fun homeIsOurs() = ours(FLAG_SYSTEM)

    /** A lock screen without a wallpaper of its own shows the one of the home screen. */
    fun lockIsOurs() = if (manager.getWallpaperId(FLAG_LOCK) < 0) homeIsOurs() else Build.VERSION.SDK_INT >= 34 && ours(FLAG_LOCK)

    /** Android 13 and later let an app read the wallpaper only with "all files access". */
    fun allowed() = if (Build.VERSION.SDK_INT >= 33) Environment.isExternalStorageManager()
    else app.checkSelfPermission(READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED

    /** Android gives every wallpaper a new number, so a changed number means a changed picture. */
    private fun number(which: Int, ours: Boolean) = if (ours) 0 else manager.getWallpaperId(which)

    fun state(): JSONObject {
        val saved = library.backup
        val (home, lock) = homeIsOurs() to lockIsOurs()
        fun same(key: String, which: Int, ours: Boolean) = ours || saved?.optInt(key) == number(which, false)
        return JSONObject().put("allowed", allowed()).put("saved", saved != null)
            .put("fresh", home && lock || saved != null && same("homeNumber", FLAG_SYSTEM, home) && same("lockNumber", FLAG_LOCK, lock))
            .put("home", file("home").exists()).put("lock", file("lock").exists())
            .put("live", saved?.optString("live").orEmpty())
    }

    /** Copies what Android shows now, except where it already shows this app. */
    fun take() {
        val saved = library.backup ?: JSONObject()
        if (!homeIsOurs()) {
            val other = manager.wallpaperInfo
            // Another live wallpaper is a program, not a picture. Its name is all that can be kept.
            saved.put("live", other?.loadLabel(app.packageManager)?.toString().orEmpty())
            copy("home", if (other == null) manager.getWallpaperFile(FLAG_SYSTEM) else null)
            saved.put("homeNumber", number(FLAG_SYSTEM, false))
        }
        if (!lockIsOurs()) {
            copy("lock", manager.getWallpaperFile(FLAG_LOCK))
            saved.put("lockNumber", number(FLAG_LOCK, false))
        }
        library.edit { it.put("backup", saved) }
    }

    private fun copy(screen: String, from: ParcelFileDescriptor?) {
        if (from == null) file(screen).delete()
        else ParcelFileDescriptor.AutoCloseInputStream(from).use { keep(screen, it) }
    }

    /** A picture the person picked, for phones where Android does not hand over the real one. */
    fun choose(from: InputStream) {
        keep("home", from)
        file("lock").delete()
        library.edit {
            it.put("backup", JSONObject().put("homeNumber", number(FLAG_SYSTEM, false)).put("lockNumber", number(FLAG_LOCK, false)))
        }
    }

    private fun keep(screen: String, from: InputStream) {
        folder.mkdirs()
        val new = File(folder, "$screen.new")
        new.outputStream().use { from.copyTo(it) }
        val head = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(new.path, head)
        check(head.outWidth > 0) { "this is not a picture" }
        check(new.renameTo(file(screen))) { "cannot write the backup" }
        // A second copy in the photo gallery outlives this app.
        if (Build.VERSION.SDK_INT >= 29) runCatching { share(screen, head.outMimeType) }.onFailure { Log.w("amoled-live", "gallery copy", it) }
    }

    private fun share(screen: String, type: String) {
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, "$screen-${System.currentTimeMillis() / 1000}")
            put(MediaStore.Images.Media.MIME_TYPE, type)
            put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/amoled-live")
        }
        val at = checkNotNull(app.contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values))
        checkNotNull(app.contentResolver.openOutputStream(at)).use { out -> file(screen).inputStream().use { it.copyTo(out) } }
    }

    /** Puts the old pictures back, only on the screens this app holds. */
    fun restore() {
        val saved = checkNotNull(library.backup) { "there is no backup" }
        val (home, lock) = homeIsOurs() to lockIsOurs()
        val ownLock = file("lock").exists()
        if (home) put("home", if (lock && !ownLock) FLAG_SYSTEM or FLAG_LOCK else FLAG_SYSTEM)
        if (lock && ownLock) put("lock", FLAG_LOCK)
        else if (lock && !home) manager.clear(FLAG_LOCK)
        saved.put("homeNumber", number(FLAG_SYSTEM, false)).put("lockNumber", number(FLAG_LOCK, false))
        library.edit { it.put("backup", saved) }
    }

    private fun put(screen: String, which: Int) {
        // No picture: the phone still had the wallpaper it came with.
        if (file(screen).exists()) file(screen).inputStream().use { manager.setStream(it, null, true, which) } else manager.clear(which)
    }
}
