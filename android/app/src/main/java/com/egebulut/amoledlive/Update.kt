package com.egebulut.amoledlive

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build
import android.widget.Toast
import org.json.JSONObject
import java.io.File

/**
 * A newer version of this app from the releases on GitHub, checked against their signed list.
 * The same as player/src/update.rs, except that Android does the installing and asks first.
 */
class Update(private val app: Context, private val library: Library) {
    private val file = File(app.cacheDir, "update.apk")

    /** Downloads what is new, so that installing takes one tap. */
    fun look(): JSONObject = synchronized(Update) {
        val list = library.get("${BuildConfig.RELEASES}/SHA256SUMS", 64 shl 10)
        library.verify(list, library.get("${BuildConfig.RELEASES}/SHA256SUMS.sig", 1024))
        val (version, sha256) = newer(String(list), BuildConfig.VERSION_NAME) ?: run {
            file.delete()
            return JSONObject().put("state", "current").put("version", BuildConfig.VERSION_NAME)
        }
        if (!file.exists() || Package.sha256(file.readBytes()) != sha256) {
            val bytes = library.get("${BuildConfig.RELEASES}/amoled-live-$version$PACKAGE", 64 shl 20)
            check(Package.sha256(bytes) == sha256) { "the download does not match the signed list, refusing it" }
            library.write(file, bytes)
        }
        return JSONObject().put("state", "ready").put("version", version)
    }

    fun install() {
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(app.packageName)
        // Works from the second update on, when this app is the one that installed itself.
        if (Build.VERSION.SDK_INT >= 31) params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        val installer = app.packageManager.packageInstaller
        installer.openSession(installer.createSession(params)).use { session ->
            session.openWrite("app", 0, file.length()).use { out ->
                file.inputStream().use { it.copyTo(out) }
                session.fsync(out)
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
            session.commit(PendingIntent.getBroadcast(app, 0, Intent(app, InstallAnswer::class.java), flags).intentSender)
        }
    }

    companion object {
        private const val PACKAGE = "-android.apk"

        private fun number(version: String) = version.split('.').map { it.toIntOrNull() ?: return null }.takeIf { it.size == 3 }

        /** The version and checksum of the app in the list, if it is newer than [own]. */
        fun newer(list: String, own: String): Pair<String, String>? {
            val (sha256, name) = list.lines().find { it.endsWith(PACKAGE) }?.split("  ", limit = 2)?.takeIf { it.size == 2 } ?: return null
            val version = name.removePrefix("amoled-live-").removeSuffix(PACKAGE)
            val (new, old) = (number(version) ?: return null) to (number(own.substringBefore('-')) ?: return null)
            val first = new.indices.find { new[it] != old[it] } ?: return null
            return if (new[first] > old[first]) version to sha256 else null
        }
    }
}

/** Android's answer to an install: usually its own question to the person, which has to be opened. */
class InstallAnswer : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                @Suppress("DEPRECATION")
                val question = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT) ?: return
                context.startActivity(question.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            }
            PackageInstaller.STATUS_SUCCESS, PackageInstaller.STATUS_FAILURE_ABORTED -> Unit
            else -> Toast.makeText(context, intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE), Toast.LENGTH_LONG).show()
        }
    }
}
