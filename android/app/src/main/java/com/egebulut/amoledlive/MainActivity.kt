package com.egebulut.amoledlive

import android.annotation.SuppressLint
import android.app.Activity
import android.app.WallpaperManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Intent
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.WindowInsets
import android.webkit.ServiceWorkerController
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.TextView
import android.widget.Toast
import org.json.JSONArray
import org.json.JSONObject

/** The first one that can unpack a wallpaper (DecompressionStream, deflate-raw). */
private const val OLDEST_WEBVIEW = 103
private const val HOST = "amoled.localhost"
private const val POLICY =
    "default-src 'self'; img-src 'self' blob: data:; style-src 'self' 'unsafe-inline'; object-src 'none'; base-uri 'none'"

/**
 * The gallery page in a WebView with no way out: every request is answered here, from
 * assets, from the library, or from the verified gallery. Nothing the page does reaches
 * the network, the file system or a JavaScript interface.
 */
class MainActivity : Activity() {
    private lateinit var library: Library
    private var page: WebView? = null
    private var wasActive = false

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        library = Library.of(this)
        wasActive = library.isActive()
        val view = try {
            WebView(this).takeIf { v ->
                val version = Regex("Chrome/(\\d+)").find(v.settings.userAgentString)?.groupValues?.get(1)?.toInt()
                version == null || version >= OLDEST_WEBVIEW
            }
        } catch (_: RuntimeException) {
            null
        }
        if (view == null) {
            setContentView(TextView(this).apply { setText(R.string.no_webview); setPadding(64, 200, 64, 64) })
            return
        }
        page = view
        view.setBackgroundColor(Color.BLACK)
        view.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            blockNetworkLoads = true
        }
        ServiceWorkerController.getInstance().serviceWorkerWebSettings.blockNetworkLoads = true
        view.webViewClient = Client()
        if (Build.VERSION.SDK_INT >= 30) {
            view.setOnApplyWindowInsetsListener { v, insets ->
                val i = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout() or WindowInsets.Type.ime())
                (v.layoutParams as android.view.ViewGroup.MarginLayoutParams).setMargins(i.left, i.top, i.right, i.bottom)
                v.requestLayout()
                WindowInsets.CONSUMED
            }
        }
        setContentView(view)
        view.loadUrl("https://$HOST/")
    }

    override fun onResume() {
        super.onResume()
        page?.onResume()
        // Back from Android's own wallpaper screen: the switch and the labels may have changed.
        val active = library.isActive()
        if (active != wasActive) page?.reload()
        wasActive = active
    }

    override fun onPause() {
        page?.onPause()
        super.onPause()
    }

    override fun onDestroy() {
        page?.destroy()
        super.onDestroy()
    }

    private inner class Client : WebViewClient() {
        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) =
            request.url.scheme != "https" || request.url.host != HOST

        override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse {
            val url = request.url
            if (url.scheme != "https" || url.host != HOST || url.port != -1) return reply(403, "Forbidden", "text/plain", ByteArray(0))
            val path = url.path.orEmpty().trimStart('/').ifEmpty { "index.html" }
            return try {
                val (type, body) = answer(path) { JSONObject(url.getQueryParameter("d") ?: "{}") }
                reply(200, "OK", type, body)
            } catch (e: Exception) {
                reply(400, "Bad Request", "text/plain", (e.message ?: e.javaClass.simpleName).toByteArray())
            }
        }

        private fun reply(status: Int, reason: String, type: String, body: ByteArray): WebResourceResponse {
            val charset = if (type.startsWith("text/") || type == "application/json") "utf-8" else null
            val headers = mapOf("Content-Security-Policy" to POLICY, "Cache-Control" to "no-store")
            return WebResourceResponse(type, charset, status, reason, headers, body.inputStream())
        }
    }

    private fun answer(path: String, input: () -> JSONObject): Pair<String, ByteArray> {
        if (path.startsWith("api/")) return "application/json" to api(path.drop(4), input()).toString().toByteArray()
        if (path == "index.json") return "application/json" to library.index()
        val folder = path.substringBefore('/', "")
        if (folder.isEmpty()) return typeOf(path) to assets.open(path).use { it.readBytes() }
        val id = path.substringAfter('/').substringBeforeLast('.')
        require(Manifest.isSlug(id)) { "not found" }
        return when (folder) {
            "t" -> "image/jpeg" to if (library.posterFile(id).exists()) library.posterFile(id).readBytes() else library.fetch("t/$id.jpg", 4 shl 20)
            "p" -> "application/octet-stream" to if (library.packageFile(id).exists()) library.packageFile(id).readBytes() else library.download(id)
            else -> throw IllegalArgumentException("not found")
        }
    }

    private fun typeOf(name: String) = when (name.substringAfterLast('.')) {
        "html" -> "text/html"
        "css" -> "text/css"
        "js" -> "text/javascript"
        "png" -> "image/png"
        "woff2" -> "font/woff2"
        else -> "application/octet-stream"
    }

    /** The same requests as `api` in player/src/app.rs. */
    private fun api(name: String, input: JSONObject): JSONObject {
        if (name == "state") return library.state()
        if (name == "enabled") {
            val on = input.optBoolean("on")
            library.edit { it.put("enabled", on) }
            if (on && library.applied != null) showWallpaper()
            return done()
        }
        val id = input.optString("id")
        require(Manifest.isSlug(id)) { "bad id" }
        when (name) {
            "install" -> library.install(id)
            "apply" -> {
                Manifest.of(library.load(id))
                library.edit { it.put("applied", id).put("enabled", true) }
                showWallpaper()
            }
            "tune" -> {
                val params = input.optJSONObject("params") ?: JSONObject()
                val rows = if (input.isNull("rows")) null else input.getInt("rows")
                require(Manifest.okRows(rows)) { "rows must be 24-200" }
                val manifest = Manifest.of(library.load(id))
                manifest.uniforms(params)
                require(params.keys().asSequence().all { key -> manifest.params.any { it.name == key } }) { "unknown parameter" }
                val saved = JSONObject().put("params", params).put("rows", rows ?: JSONObject.NULL)
                library.edit { c -> c.put("saved", (c.optJSONObject("saved") ?: JSONObject()).put(id, saved)) }
            }
            "favorite" -> library.edit { c ->
                val old = c.optJSONArray("favorites") ?: JSONArray()
                val kept = (0 until old.length()).map(old::getString).filter { it != id }
                c.put("favorites", JSONArray(if (input.optBoolean("on")) kept + id else kept))
            }
            "delete" -> library.delete(id)
            "restore" -> library.restore(id)
            "remix" -> {
                val from = input.optString("from")
                require(Manifest.isSlug(from)) { "bad id" }
                library.remix(from, id, input)
            }
            else -> throw IllegalArgumentException("unknown request")
        }
        return done()
    }

    private fun done() = JSONObject().put("ok", true)

    /** Android asks the user once. After that the running service switches by itself. */
    private fun showWallpaper() {
        if (library.isActive()) return
        runOnUiThread {
            val service = ComponentName(this, LiveWallpaper::class.java)
            try {
                startActivity(Intent(WallpaperManager.ACTION_CHANGE_LIVE_WALLPAPER).putExtra(WallpaperManager.EXTRA_LIVE_WALLPAPER_COMPONENT, service))
            } catch (_: ActivityNotFoundException) {
                try {
                    startActivity(Intent(WallpaperManager.ACTION_LIVE_WALLPAPER_CHOOSER))
                } catch (_: ActivityNotFoundException) {
                    Toast.makeText(this, R.string.no_chooser, Toast.LENGTH_LONG).show()
                }
            }
        }
    }
}
