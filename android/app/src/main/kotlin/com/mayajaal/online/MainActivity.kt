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
    private var voiceResult: MethodChannel.Result? = null
    private var deviceAuthResult: MethodChannel.Result? = null
    private var deviceAuthCancel: android.os.CancellationSignal? = null
    private var shareChannel: MethodChannel? = null
    private var systemChannel: MethodChannel? = null
    private var pendingSystemPage: String? = null
    private var mayaAdsBridge: MayaAdsBridge? = null
    private var mayaCinema: MayaCinemaResolver? = null
    companion object {
        private const val PHONE_HINT_REQUEST = 4021
        private const val DEVICE_AUTH_REQUEST = 4022
        private const val VOICE_REQUEST = 4023
        private val downloadIo = Executors.newSingleThreadExecutor()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        captureShare(intent)
        captureSystemPage(intent)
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
        createMayaNotificationChannels()
        systemChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mayajaal/system")
        systemChannel?.setMethodCallHandler { call, result ->
                if (call.method == "takeSystemPage") {
                    result.success(pendingSystemPage)
                    pendingSystemPage = null
                } else if (call.method == "enableShortcuts") {
                    try { result.success(enableMayaShortcuts()) }
                    catch (_: Exception) { result.error("SHORTCUTS", "Launcher shortcuts unavailable", null) }
                } else if (call.method == "offlineAudioStop") {
                    stopService(Intent(this, MayaOfflineAudioService::class.java))
                    result.success(true)
                } else if (call.method == "offlineAudioStart") {
                    try {
                        val path = call.argument<String>("path") ?: error("Missing path")
                        val root = File(filesDir, "downloads").canonicalFile
                        val file = File(path).canonicalFile
                        require(hasWindowFocus() && file.path.startsWith(root.path + File.separator) &&
                            file.isFile && file.length() > 0 &&
                            file.extension.lowercase() in setOf("mp4","mkv","webm","mov","mp3","m4a","aac","ogg","opus","wav","flac"))
                        val playback = Intent(this, MayaOfflineAudioService::class.java)
                            .setAction(MayaOfflineAudioService.PLAY_FILE).putExtra("path", file.path)
                        if (Build.VERSION.SDK_INT >= 26) startForegroundService(playback) else startService(playback)
                        result.success(true)
                    } catch (_: Exception) { result.success(false) }
                } else if (call.method == "transferProgress") {
                    val count = call.argument<Int>("count") ?: 0
                    val progress = call.argument<Int>("progress") ?: -1
                    try {
                        val transfer = Intent(this, MayaTransferService::class.java)
                            .setAction(MayaTransferService.UPDATE)
                            .putExtra("count", count)
                            .putExtra("progress", progress)
                        val running = MayaTransferService.active
                        if (running != null) running.updateProgress(count, progress)
                        else if (count > 0) {
                            if (!hasWindowFocus()) {
                                result.success(false)
                                return@setMethodCallHandler
                            }
                            if (Build.VERSION.SDK_INT >= 26) startForegroundService(transfer)
                            else startService(transfer)
                        }
                        result.success(true)
                    } catch (_: Exception) { result.success(false) }
                } else if (call.method == "recognizeSpeech") {
                    if (voiceResult != null) {
                        result.error("VOICE_BUSY", "Voice input already open", null)
                    } else {
                        voiceResult = result
                        try {
                            val locale = if (call.arguments == "en") "en-IN" else "hi-IN"
                            val speech = Intent(android.speech.RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                                .putExtra(android.speech.RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                                    android.speech.RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                                .putExtra(android.speech.RecognizerIntent.EXTRA_LANGUAGE, locale)
                                .putExtra(android.speech.RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                                .putExtra(android.speech.RecognizerIntent.EXTRA_PROMPT, "Speak to MayaJaal")
                            startActivityForResult(speech, VOICE_REQUEST)
                        } catch (_: Exception) {
                            voiceResult = null
                            result.error("VOICE_UNAVAILABLE", "Android speech recognition unavailable", null)
                        }
                    }
                } else if (call.method == "deviceAuthAvailable") {
                    result.success(getSystemService(android.app.KeyguardManager::class.java).isDeviceSecure)
                } else if (call.method == "confirmDeviceAuth") {
                    confirmDeviceAuth(result)
                } else if (call.method == "deviceHealth") {
                    try { result.success(mayaDeviceHealth()) }
                    catch (_: Exception) { result.error("DEVICE_HEALTH", "Device status unavailable", null) }
                } else if (call.method == "localNotificationTest") {
                    try { result.success(mayaLocalNotificationTest()) }
                    catch (_: Exception) { result.error("LOCAL_TEST", "Local notification unavailable", null) }
                } else if (call.method == "downloadCompleted") {
                    try { result.success(mayaLocalNotification("maya_downloads_v1", 4902,
                        "MayaJaal download complete", "Your offline download is ready in MayaJaal.")) }
                    catch (_: Exception) { result.error("LOCAL_NOTICE", "Local notification unavailable", null) }
                } else if (call.method != "openSettings") {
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
                        "data" -> if (Build.VERSION.SDK_INT >= 24)
                            Intent(android.provider.Settings.ACTION_IGNORE_BACKGROUND_DATA_RESTRICTIONS_SETTINGS, pkg)
                            else Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg)
                        "battery" -> Intent(android.provider.Settings.ACTION_BATTERY_SAVER_SETTINGS)
                        "storage" -> Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg)
                        "network" -> Intent(android.provider.Settings.ACTION_WIRELESS_SETTINGS)
                        "channel_premiere", "channel_updates", "channel_test", "channel_downloads" ->
                            if (Build.VERSION.SDK_INT >= 26)
                                Intent(android.provider.Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                                    .putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName)
                                    .putExtra(android.provider.Settings.EXTRA_CHANNEL_ID, when (call.arguments as? String) {
                                        "channel_premiere" -> "maya_premiere_v1"
                                        "channel_updates" -> "maya_updates_v1"
                                        "channel_downloads" -> "maya_downloads_v1"
                                        else -> "maya_test_v1"
                                    })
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

    private fun completeDeviceAuth(success: Boolean) {
        val callback = deviceAuthResult
        deviceAuthResult = null
        deviceAuthCancel = null
        callback?.success(success)
    }

    @Suppress("DEPRECATION")
    private fun confirmDeviceAuth(result: MethodChannel.Result) {
        if (deviceAuthResult != null) { result.success(false); return }
        val keyguard = getSystemService(android.app.KeyguardManager::class.java)
        if (!keyguard.isDeviceSecure) { result.success(false); return }
        deviceAuthResult = result
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                val prompt = android.hardware.biometrics.BiometricPrompt.Builder(this)
                    .setTitle("Verify your identity")
                    .setSubtitle("Protect MayaJaal account and wallet access")
                    .setAllowedAuthenticators(android.hardware.biometrics.BiometricManager.Authenticators.BIOMETRIC_STRONG or
                        android.hardware.biometrics.BiometricManager.Authenticators.DEVICE_CREDENTIAL)
                    .build()
                val cancellation = android.os.CancellationSignal()
                deviceAuthCancel = cancellation
                prompt.authenticate(cancellation, mainExecutor,
                    object : android.hardware.biometrics.BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(value: android.hardware.biometrics.BiometricPrompt.AuthenticationResult?) {
                            completeDeviceAuth(true)
                        }
                        override fun onAuthenticationError(code: Int, message: CharSequence?) {
                            completeDeviceAuth(false)
                        }
                    })
            } else {
                val intent = keyguard.createConfirmDeviceCredentialIntent("Verify your identity", "Protect MayaJaal account access")
                if (intent == null) completeDeviceAuth(false)
                else startActivityForResult(intent, DEVICE_AUTH_REQUEST)
            }
        } catch (_: Exception) { completeDeviceAuth(false) }
    }

    private fun captureSystemPage(intent: Intent?) {
        if (intent?.action != "com.mayajaal.online.OPEN_SYSTEM_PAGE") return
        val page = intent.getStringExtra("maya_system_page")
        if (page in setOf("system", "downloads", "notifications")) pendingSystemPage = page
        intent.removeExtra("maya_system_page")
    }

    private fun enableMayaShortcuts(): Boolean {
        if (Build.VERSION.SDK_INT < 25) return false
        val manager = getSystemService(android.content.pm.ShortcutManager::class.java)
        val pages = listOf("downloads" to "Downloads", "notifications" to "Notifications", "system" to "System settings")
        val shortcuts = pages.take(manager.maxShortcutCountPerActivity).map { (page, label) ->
            android.content.pm.ShortcutInfo.Builder(this, "maya_" + page)
                .setShortLabel(label)
                .setIcon(android.graphics.drawable.Icon.createWithResource(this, R.mipmap.ic_launcher))
                .setIntent(MayaSystemTile.openPage(this, page))
                .build()
        }
        return manager.addDynamicShortcuts(shortcuts)
    }

    private fun createMayaNotificationChannels() {
        if (Build.VERSION.SDK_INT < 26) return
        val manager = getSystemService(android.app.NotificationManager::class.java)
        val channels = listOf(
            Triple("maya_premiere_v1", "Premiere & new releases", "New titles available on MayaJaal"),
            Triple("maya_updates_v1", "App updates", "New MayaJaal versions"),
            Triple("maya_test_v1", "Connection tests", "Notification tests requested by you"),
            Triple("maya_downloads_v1", "Downloads", "Completed offline downloads")
        )
        for ((id, name, detail) in channels) {
            val channel = android.app.NotificationChannel(id, name, android.app.NotificationManager.IMPORTANCE_DEFAULT)
            channel.description = detail
            channel.lockscreenVisibility = android.app.Notification.VISIBILITY_PRIVATE
            manager.createNotificationChannel(channel)
        }
    }

    private fun mayaLocalNotificationTest(): String =
        mayaLocalNotification("maya_test_v1", 4901, "MayaJaal device test",
            "Android can display notifications from this device.")

    private fun mayaLocalNotification(channelId: String, noticeId: Int, title: String, message: String): String {
        val manager = getSystemService(android.app.NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED) return "permission_denied"
        if (Build.VERSION.SDK_INT >= 24 && !manager.areNotificationsEnabled()) return "permission_denied"
        createMayaNotificationChannels()
        if (Build.VERSION.SDK_INT >= 26 &&
            manager.getNotificationChannel(channelId)?.importance == android.app.NotificationManager.IMPORTANCE_NONE) return "channel_disabled"
        val pendingIntent = android.app.PendingIntent.getActivity(this, noticeId,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= 26) android.app.Notification.Builder(this, channelId)
            else android.app.Notification.Builder(this)
        val icon = resources.getIdentifier("ic_stat_onesignal_default", "drawable", packageName)
        manager.notify(noticeId, builder.setSmallIcon(if (icon != 0) icon else android.R.drawable.ic_dialog_info)
            .setContentTitle(title)
            .setContentText(message)
            .setVisibility(android.app.Notification.VISIBILITY_PRIVATE)
            .setAutoCancel(true).setContentIntent(pendingIntent).build())
        return "posted"
    }

    private fun mayaDeviceHealth(): Map<String, Any?> {
        val power = getSystemService(android.os.PowerManager::class.java)
        val activity = getSystemService(android.app.ActivityManager::class.java)
        val connectivity = getSystemService(android.net.ConnectivityManager::class.java)
        val caps = connectivity.getNetworkCapabilities(connectivity.activeNetwork)
        val battery = getSystemService(android.os.BatteryManager::class.java)
        val disk = android.os.StatFs(filesDir.absolutePath)
        val manager = getSystemService(android.app.NotificationManager::class.java)
        val uid = android.os.Process.myUid()
        val receive = android.net.TrafficStats.getUidRxBytes(uid)
        val send = android.net.TrafficStats.getUidTxBytes(uid)
        val transport = when {
            caps == null -> "none"
            caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_VPN) -> "vpn"
            caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_CELLULAR) -> "mobile"
            caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
            else -> "other"
        }
        fun channel(id: String): String {
            if (Build.VERSION.SDK_INT < 26) return "unsupported"
            val value = manager.getNotificationChannel(id) ?: return "missing"
            return if (value.importance == android.app.NotificationManager.IMPORTANCE_NONE) "disabled" else "enabled"
        }
        return mapOf(
            "androidSdk" to Build.VERSION.SDK_INT,
            "batteryPercent" to battery.getIntProperty(android.os.BatteryManager.BATTERY_PROPERTY_CAPACITY).takeIf { it in 0..100 },
            "batterySaver" to power.isPowerSaveMode,
            "backgroundRestricted" to if (Build.VERSION.SDK_INT >= 28) activity.isBackgroundRestricted else null,
            "batteryExempt" to power.isIgnoringBatteryOptimizations(packageName),
            "network" to transport,
            "internetValidated" to (caps?.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true),
            "metered" to connectivity.isActiveNetworkMetered,
            "dataSaver" to if (Build.VERSION.SDK_INT >= 24) connectivity.restrictBackgroundStatus == android.net.ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED else null,
            "receivedSinceBoot" to receive.takeIf { it >= 0 },
            "sentSinceBoot" to send.takeIf { it >= 0 },
            "storageAvailable" to disk.availableBytes,
            "storageTotal" to disk.totalBytes,
            "premiereChannel" to channel("maya_premiere_v1"),
            "updatesChannel" to channel("maya_updates_v1"),
            "testChannel" to channel("maya_test_v1"),
            "downloadsChannel" to channel("maya_downloads_v1")
        )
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
        if (requestCode == VOICE_REQUEST) {
            val callback = voiceResult
            voiceResult = null
            val words = if (resultCode == Activity.RESULT_OK)
                data?.getStringArrayListExtra(android.speech.RecognizerIntent.EXTRA_RESULTS)
                    ?.firstOrNull()?.trim()?.take(1000) else null
            callback?.success(words)
            return
        }
        if (requestCode == DEVICE_AUTH_REQUEST) {
            completeDeviceAuth(resultCode == Activity.RESULT_OK)
            return
        }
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
        stopService(Intent(this, MayaTransferService::class.java))
        completePhoneHint(null)
        voiceResult?.success(null)
        voiceResult = null
        deviceAuthCancel?.cancel()
        completeDeviceAuth(false)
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
        captureSystemPage(intent)
        systemChannel?.invokeMethod("systemPageAvailable", null)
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
