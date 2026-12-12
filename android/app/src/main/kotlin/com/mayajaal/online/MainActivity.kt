package com.mayajaal.online
import io.flutter.embedding.android.FlutterActivity
import android.content.Intent
import android.app.Activity
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.provider.ContactsContract
import com.google.android.gms.auth.api.identity.GetPhoneNumberHintIntentRequest
import com.google.android.gms.auth.api.identity.Identity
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
    private var phoneHintResult: MethodChannel.Result? = null
    private var shareChannel: MethodChannel? = null
    private var mayaAdsBridge: MayaAdsBridge? = null
    private var mayaCinema: MayaCinemaResolver? = null
    companion object {
        private const val PHONE_HINT_REQUEST = 4021
        private val downloadIo = Executors.newSingleThreadExecutor()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        captureShare(intent)
        MayaUpdateBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        val ads = MayaAdsBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        mayaAdsBridge = ads
        val cinema = MayaCinemaResolver(this, flutterEngine.dartExecutor.binaryMessenger)
        mayaCinema = cinema
        flutterEngine.platformViewsController.registry.registerViewFactory("mayajaal/cinema_source", cinema.factory())
        flutterEngine.platformViewsController.registry.registerViewFactory("mayajaal/inmobi_slot", ads.factory())
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mayajaal/downloads")
            .setMethodCallHandler { call, result ->
                if (call.method != "publish") {
                    result.notImplemented()
                } else {
                    val path = call.argument<String>("path")
                    val name = call.argument<String>("name")
                    val mime = call.argument<String>("mime")
                    val gallery = call.argument<Boolean>("gallery") == true
                    if (path == null || name == null) {
                        result.error("BAD_ARGUMENT", "Missing download information", null)
                    } else {
                        downloadIo.execute {
                            try {
                                val saved = publishDownload(path, name, mime, gallery)
                                runOnUiThread { result.success(saved) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("PUBLIC_STORAGE", e.message, null) }
                            }
                        }
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mayajaal/system")
            .setMethodCallHandler { call, result ->
                if (call.method != "openSettings") {
                    result.notImplemented()
                } else {
                    val pkg = Uri.parse("package:$packageName")
                    val intent = when (call.arguments as? String) {
                        "notifications" -> if (Build.VERSION.SDK_INT >= 26)
                            Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName)
                            else Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg)
                        "links" -> if (Build.VERSION.SDK_INT >= 31)
                            Intent(android.provider.Settings.ACTION_APP_OPEN_BY_DEFAULT_SETTINGS, pkg)
                            else Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg)
                        "pip" -> if (Build.VERSION.SDK_INT >= 26)
                            Intent("android.settings.PICTURE_IN_PICTURE_SETTINGS", pkg)
                            else Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg)
                        "updates" -> if (Build.VERSION.SDK_INT >= 26)
                            Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, pkg)
                            else Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg)
                        "app" -> Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg)
                        else -> null
                    }
                    if (intent == null) {
                        result.error("BAD_ARGUMENT", "Unknown settings page", null)
                    } else {
                        try {
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            try {
                                startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg))
                                result.success(true)
                            } catch (_: Exception) { result.success(false) }
                        }
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mayajaal/pip")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "enter" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                            !packageManager.hasSystemFeature(android.content.pm.PackageManager.FEATURE_PICTURE_IN_PICTURE)) {
                            result.success(false)
                        } else {
                            try {
                                val params = android.app.PictureInPictureParams.Builder()
                                    .setAspectRatio(android.util.Rational(16, 9)).build()
                                result.success(enterPictureInPictureMode(params))
                            } catch (_: Exception) { result.success(false) }
                        }
                    }
                    "active" -> result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && isInPictureInPictureMode)
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mayajaal/telegram_device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "phoneHint" -> requestPhoneHint(result)
                    "contacts", "prepareCover" -> downloadIo.execute {
                        try {
                            val value = if (call.method == "contacts") readTelegramContacts()
                                else prepareTelegramCover(requireNotNull(call.arguments as? String))
                            runOnUiThread { result.success(value) }
                        } catch (_: Exception) {
                            runOnUiThread { result.error("TELEGRAM_DEVICE", "Device request failed", null) }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        shareChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mayajaal/share")
        shareChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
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

    private fun requestPhoneHint(result: MethodChannel.Result) {
        if (phoneHintResult != null) {
            result.success(null)
            return
        }
        phoneHintResult = result
        Identity.getSignInClient(this)
            .getPhoneNumberHintIntent(GetPhoneNumberHintIntentRequest.builder().build())
            .addOnSuccessListener { pendingIntent ->
                try {
                    startIntentSenderForResult(pendingIntent.intentSender, PHONE_HINT_REQUEST, null, 0, 0, 0)
                } catch (_: Exception) { completePhoneHint(null) }
            }
            .addOnFailureListener { completePhoneHint(null) }
    }

    private fun completePhoneHint(number: String?) {
        val result = phoneHintResult
        phoneHintResult = null
        result?.success(number)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PHONE_HINT_REQUEST) return
        val number = if (resultCode == Activity.RESULT_OK && data != null) {
            runCatching { Identity.getSignInClient(this).getPhoneNumberFromIntent(data) }.getOrNull()
        } else null
        completePhoneHint(number)
    }

    private fun readTelegramContacts(): List<Map<String, String>> {
        val phone = ContactsContract.CommonDataKinds.Phone.CONTENT_URI
        val columns = arrayOf(ContactsContract.CommonDataKinds.Phone.NUMBER,
            ContactsContract.CommonDataKinds.Phone.NORMALIZED_NUMBER,
            ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME)
        val contacts = linkedMapOf<String, String>()
        contentResolver.query(phone, columns, null, null, null)?.use { cursor ->
            while (cursor.moveToNext()) {
                val number = (cursor.getString(1) ?: cursor.getString(0) ?: continue).trim()
                if (number.isNotEmpty()) contacts.putIfAbsent(number, cursor.getString(2).orEmpty())
            }
        }
        return contacts.map { (number, name) -> mapOf("number" to number, "name" to name) }
    }

    private fun prepareTelegramCover(path: String): String {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, options)
        require(options.outWidth > 0 && options.outHeight > 0)
        val longestSide = maxOf(options.outWidth, options.outHeight)
        options.inSampleSize = 1
        while (longestSide / options.inSampleSize > 1600) options.inSampleSize *= 2
        options.inJustDecodeBounds = false
        val bitmap = requireNotNull(BitmapFactory.decodeFile(path, options))
        try {
            val temp = File.createTempFile("maya-telegram-cover-", ".jpg", cacheDir)
            try {
                temp.outputStream().use { check(bitmap.compress(Bitmap.CompressFormat.JPEG, 88, it)) }
                return temp.absolutePath
            } catch (error: Exception) {
                temp.delete()
                throw error
            }
        } finally { bitmap.recycle() }
    }

    override fun onResume() {
        super.onResume()
        mayaAdsBridge?.resume()
        mayaCinema?.resume()
    }

    override fun onDestroy() {
        completePhoneHint(null)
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

    private fun publishDownload(path: String, name: String, suppliedMime: String?, gallery: Boolean): String {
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
        val toGallery = gallery && mime.startsWith("video/")
        val publicDirectory = if (toGallery) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_DOWNLOADS
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, mime)
                put(MediaStore.MediaColumns.RELATIVE_PATH, publicDirectory + "/MayaJaal/")
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val collection = if (toGallery) MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY) else MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            val uri = contentResolver.insert(collection, values)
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
            val folder = File(Environment.getExternalStoragePublicDirectory(publicDirectory), "MayaJaal")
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
