package com.mayajaal.online
import io.flutter.embedding.android.FlutterActivity
import android.content.Intent
import android.view.WindowManager
import java.util.ArrayDeque
import android.content.ContentValues
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import java.io.File
import java.util.Locale
import java.util.concurrent.Executors
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val pending = ArrayDeque<String>()
    private var shareChannel: MethodChannel? = null
    private var mayaAdsBridge: MayaAdsBridge? = null
    private var mayaCinema: MayaCinemaResolver? = null
    private var pipChannel: MethodChannel? = null
    private var pipArmed = false
    private var pipRatio = android.util.Rational(16, 9)
    private fun pipSupported() = Build.VERSION.SDK_INT >= 26 &&
        packageManager.hasSystemFeature(android.content.pm.PackageManager.FEATURE_PICTURE_IN_PICTURE)

    private fun configurePip(armed: Boolean, ratio: Double) {
        pipArmed = armed && pipSupported()
        pipRatio = android.util.Rational((ratio.coerceIn(0.5, 2.0) * 1000).toInt(), 1000)
        if (Build.VERSION.SDK_INT >= 26 && pipSupported() && !isInPictureInPictureMode) {
            try {
                val params = android.app.PictureInPictureParams.Builder().setAspectRatio(pipRatio)
                if (Build.VERSION.SDK_INT >= 31) params.setAutoEnterEnabled(pipArmed)
                setPictureInPictureParams(params.build())
            } catch (_: Exception) { pipArmed = false }
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (Build.VERSION.SDK_INT in 26..30 && pipArmed && pipSupported()) {
            try {
                enterPictureInPictureMode(android.app.PictureInPictureParams.Builder().setAspectRatio(pipRatio).build())
            } catch (_: Exception) { pipArmed = false }
        }
    }

    override fun onPictureInPictureModeChanged(inPip: Boolean, configuration: android.content.res.Configuration) {
        super.onPictureInPictureModeChanged(inPip, configuration)
        pipChannel?.invokeMethod("changed", inPip)
    }

    companion object {
        private val downloadIo = Executors.newSingleThreadExecutor()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        captureShare(intent)
        pipChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mayajaal/pip")
        pipChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "configure" -> {
                    configurePip(call.argument<Boolean>("enabled") == true, call.argument<Double>("ratio") ?: 1.777)
                    result.success(pipArmed)
                }
                "active" -> result.success(Build.VERSION.SDK_INT >= 26 && isInPictureInPictureMode)
                else -> result.notImplemented()
            }
        }
        val ads = MayaAdsBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        mayaAdsBridge = ads
        val cinema = MayaCinemaResolver(this, flutterEngine.dartExecutor.binaryMessenger)
        mayaCinema = cinema
        flutterEngine.platformViewsController.registry.registerViewFactory("mayajaal/cinema_source", cinema.factory())
        flutterEngine.platformViewsController.registry.registerViewFactory("mayajaal/startio_slot", ads.factory())
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mayajaal/downloads")
            .setMethodCallHandler { call, result ->
                if (call.method != "publish") {
                    result.notImplemented()
                } else {
                    val path = call.argument<String>("path")
                    val name = call.argument<String>("name")
                    val mime = call.argument<String>("mime")
                    if (path == null || name == null) {
                        result.error("BAD_ARGUMENT", "Missing download information", null)
                    } else {
                        downloadIo.execute {
                            try {
                                val saved = publishDownload(path, name, mime)
                                runOnUiThread { result.success(saved) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("PUBLIC_STORAGE", e.message, null) }
                            }
                        }
                    }
                }
            }
        shareChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mayajaal/share")
        shareChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "rewardDeviceId" -> {
                    try {
                        result.success(android.provider.Settings.Secure.getString(contentResolver, android.provider.Settings.Secure.ANDROID_ID))
                    } catch (_: Exception) {
                        result.success(null)
                    }
                }
                "keepScreenOn" -> {
                        if (call.arguments == true) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(null)
                    }
                    "takeSharedText" -> result.success(pending.pollFirst())
                else -> result.notImplemented()
            }
        }
    }

    override fun onResume() {
        super.onResume()
        mayaAdsBridge?.resume()
        mayaCinema?.resume()
    }

    override fun onDestroy() {
        configurePip(false, 1.777)
        pipChannel?.setMethodCallHandler(null)
        pipChannel = null
        mayaCinema?.destroy()
        mayaCinema = null
        mayaAdsBridge?.destroy()
        mayaAdsBridge = null
        super.onDestroy()
    }

    override fun onPause() {
        mayaCinema?.pause()
        mayaAdsBridge?.pause()
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        super.onPause()
    }

    override fun onSaveInstanceState(outState: android.os.Bundle) {
        super.onSaveInstanceState(outState)
        mayaAdsBridge?.saveTransitionState(outState)
    }

    override fun onRestoreInstanceState(savedInstanceState: android.os.Bundle) {
        mayaAdsBridge?.restoreTransitionState(savedInstanceState)
        super.onRestoreInstanceState(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        captureShare(intent)
        shareChannel?.invokeMethod("shareAvailable", null)
    }

    private fun publishDownload(path: String, name: String, suppliedMime: String?): String {
        val source = File(path).canonicalFile
        val privateRoot = File(filesDir, "downloads").canonicalFile
        require(source.path.startsWith(privateRoot.path + File.separator) && source.isFile && source.length() > 0) {
            "Source must be a completed MayaJaal download"
        }
        require(!source.name.endsWith(".part") && name.isNotBlank() && name != "." && name != ".." && !name.contains('/') && !name.contains('\\') && name.none { it.isISOControl() }) {
            "Invalid download name"
        }
        val prefs = getSharedPreferences("mayajaal_public_downloads", MODE_PRIVATE)
        val previous = prefs.getString(source.path, null)
        if (previous != null) {
            val uri = Uri.parse(previous)
            val exists = try {
                if (uri.scheme == "file") File(uri.path!!).isFile
                else contentResolver.openFileDescriptor(uri, "r")?.use { true } ?: false
            } catch (_: Exception) { false }
            if (exists) return previous
        }
        val extension = name.substringAfterLast('.', "").lowercase(Locale.ROOT)
        val guessed = when (extension) {
            "mkv" -> "video/x-matroska"
            "m4a" -> "audio/mp4"
            "webm" -> "video/webm"
            else -> MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension)
        }
        val mime = suppliedMime?.takeIf {
            it.contains('/') && it != "application/octet-stream" && it != "binary/octet-stream"
        } ?: guessed ?: "application/octet-stream"
        val saved: String
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, mime)
                put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/MayaJaal/")
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = contentResolver.insert(MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY), values)
                ?: error("Could not create a public download")
            try {
                val output = contentResolver.openOutputStream(uri, "w")
                    ?: error("Could not open public download")
                val bytes = output.use { target -> source.inputStream().use { it.copyTo(target) } }
                check(bytes == source.length()) { "Incomplete public download" }
                val published = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
                check(contentResolver.update(uri, published, null, null) > 0) { "Could not publish download" }
            } catch (e: Exception) {
                try { contentResolver.delete(uri, null, null) } catch (_: Exception) {}
                throw e
            }
            // MediaStore indexes the item; request a best-effort rescan for
            // gallery apps that additionally rely on the media scanner.
            if (mime.startsWith("video/") || mime.startsWith("image/")) {
                try {
                    @Suppress("DEPRECATION")
                    val mediaPath = contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.DATA), null, null, null)?.use { cursor ->
                        if (cursor.moveToFirst()) cursor.getString(0) else null
                    }
                    if (!mediaPath.isNullOrBlank()) {
                        MediaScannerConnection.scanFile(this, arrayOf(mediaPath), arrayOf(mime), null)
                    }
                } catch (_: Exception) { /* The public file is already published. */ }
            }
            saved = uri.toString()
        } else {
            @Suppress("DEPRECATION")
            val folder = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "MayaJaal")
            check(folder.isDirectory || folder.mkdirs()) { "Cannot create public Downloads folder" }
            val stem = name.substringBeforeLast('.', name)
            val suffix = if (extension.isEmpty()) "" else "." + name.substringAfterLast('.')
            var destination = File(folder, name)
            var index = 1
            while (!destination.createNewFile()) {
                destination = File(folder, "$stem (${index++})$suffix")
                check(index < 10000) { "Too many duplicate names" }
            }
            try {
                val bytes = destination.outputStream().use { target -> source.inputStream().use { it.copyTo(target) } }
                check(bytes == source.length()) { "Incomplete public download" }
            } catch (e: Exception) {
                destination.delete()
                throw e
            }
            MediaScannerConnection.scanFile(this, arrayOf(destination.absolutePath), arrayOf(mime), null)
            saved = Uri.fromFile(destination).toString()
        }
        prefs.edit().putString(source.path, saved).commit()
        return saved
    }

    private fun captureShare(intent: Intent?) {
        if (intent?.action != Intent.ACTION_SEND || intent.type != "text/plain") return
        val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString() ?: return
        pending.addLast(text)
        intent.removeExtra(Intent.EXTRA_TEXT)
    }
}
