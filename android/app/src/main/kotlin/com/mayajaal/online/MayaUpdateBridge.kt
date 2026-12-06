package com.mayajaal.online

import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MayaUpdateFileProvider : FileProvider()

class MayaUpdateBridge(private val activity: MainActivity, messenger: BinaryMessenger) {
    companion object {
        private val io = Executors.newSingleThreadExecutor()
    }

    init {
        MethodChannel(messenger, "mayajaal/app_update").setMethodCallHandler { call, result ->
            when (call.method) {
                "installedBuild" -> {
                    try {
                        result.success(version(activity.packageManager.getPackageInfo(activity.packageName, 0)))
                    } catch (e: Exception) {
                        result.error("VERSION", e.message, null)
                    }
                }
                "updateDirectory" -> {
                    try {
                        val dir = File(activity.filesDir, "maya_updates")
                        check(dir.isDirectory || dir.mkdirs()) { "Cannot create update storage" }
                        result.success(dir.canonicalPath)
                    } catch (e: Exception) { result.error("STORAGE", e.message, null) }
                }
                "canInstall" -> result.success(Build.VERSION.SDK_INT < 26 || activity.packageManager.canRequestPackageInstalls())
                "install" -> {
                    val path = call.argument<String>("path")
                    val expected = call.argument<Number>("build")?.toLong()
                    io.execute {
                        try {
                            require(path != null && expected != null) { "Invalid update" }
                            val apk = File(path).canonicalFile
                            val root = File(activity.filesDir, "maya_updates").canonicalFile
                            require(apk.parentFile == root && apk.name == "maya-$expected.apk" && apk.isFile) { "Invalid APK path" }
                            val pm = activity.packageManager
                            @Suppress("DEPRECATION")
                            val flags = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
                            val installed = pm.getPackageInfo(activity.packageName, flags)
                            val candidate = pm.getPackageArchiveInfo(apk.path, flags) ?: error("Invalid APK")
                            require(candidate.packageName == activity.packageName && version(candidate) == expected && expected > version(installed)) { "Update version or package does not match" }
                            val trusted = signatures(installed)
                            require(trusted.isNotEmpty() && trusted == signatures(candidate)) { "Update signing certificate does not match" }
                            activity.runOnUiThread {
                                try {
                                    if (Build.VERSION.SDK_INT >= 26 && !pm.canRequestPackageInstalls()) {
                                        activity.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + activity.packageName)))
                                        result.success("permission")
                                    } else {
                                        val uri = FileProvider.getUriForFile(activity, activity.packageName + ".maya_updates", apk)
                                        val intent = Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
                                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                        intent.clipData = android.content.ClipData.newRawUri("MayaJaal update", uri)
                                        activity.startActivity(intent)
                                        result.success("installer")
                                    }
                                } catch (e: Exception) {
                                    result.error("INSTALL", e.message, null)
                                }
                            }
                        } catch (e: Exception) {
                            activity.runOnUiThread { result.error("VERIFY", e.message, null) }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun version(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()

    @Suppress("DEPRECATION")
    private fun signatures(info: PackageInfo): Set<String> {
        val certs = if (Build.VERSION.SDK_INT >= 28) info.signingInfo?.apkContentsSigners else info.signatures
        return certs?.map { it.toCharsString() }?.toSet() ?: emptySet()
    }
}
