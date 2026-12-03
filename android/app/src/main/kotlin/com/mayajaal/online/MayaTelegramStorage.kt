package com.mayajaal.online

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import android.util.Base64
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import java.security.SecureRandom
import java.util.concurrent.Executors
import android.os.Handler
import android.os.Looper
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

// Device-private account directories and hardware-backed key when supported.
// Telegram phone/code/password values are never accepted by this channel.
object MayaTelegramStorage {
    private const val ALIAS = "maya.telegram.session.wrap.v1"
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val uidPattern = Regex("^[A-Za-z0-9_-]{1,128}$")

    fun register(context: Context, messenger: BinaryMessenger) {
        val app = context.applicationContext
        MethodChannel(messenger, "mayajaal/telegram_storage").setMethodCallHandler { call, result ->
            if (call.method != "sessionConfig") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val uid = call.argument<String>("uid")
            if (uid == null || !uidPattern.matches(uid)) {
                result.error("INVALID_ACCOUNT", "MayaJaal account required", null)
                return@setMethodCallHandler
            }
            io.execute {
                try {
                    val config = configuration(app, uid)
                    main.post { result.success(config) }
                } catch (_: Exception) {
                    main.post { result.error("SECURE_STORAGE", "Telegram secure storage unavailable", null) }
                }
            }
        }
    }

    private fun wrappingKey(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = store.getKey(ALIAS, null)
        if (existing is SecretKey) return existing
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(KeyGenParameterSpec.Builder(ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setRandomizedEncryptionRequired(true)
            .build())
        return generator.generateKey()
    }

    private fun configuration(context: Context, uid: String): Map<String, Any> {
        val root = File(context.noBackupFilesDir, "telegram_sessions").canonicalFile
        val directory = File(root, uid).canonicalFile
        require(directory.parentFile == root)
        check(directory.isDirectory || directory.mkdirs())
        val keyFile = AtomicFile(File(directory, "key.v1"))
        val key = wrappingKey()
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        val aad = uid.toByteArray(Charsets.UTF_8)
        val secret: ByteArray
        if (keyFile.baseFile.exists() || File(keyFile.baseFile.path + ".bak").exists()) {
            val stored = keyFile.readFully()
            check(stored.size == 60)
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, stored.copyOfRange(0,12)))
            cipher.updateAAD(aad)
            secret = cipher.doFinal(stored.copyOfRange(12,stored.size))
        } else {
            // Never replace the key silently if a session DB already exists.
            check(!File(directory, "db").exists())
            secret = ByteArray(32).also { SecureRandom().nextBytes(it) }
            cipher.init(Cipher.ENCRYPT_MODE, key)
            cipher.updateAAD(aad)
            val encrypted = cipher.doFinal(secret)
            check(cipher.iv.size == 12 && encrypted.size == 48)
            val output = keyFile.startWrite()
            try {
                output.write(cipher.iv + encrypted)
                keyFile.finishWrite(output)
            } catch (e: Exception) {
                keyFile.failWrite(output)
                throw e
            }
        }
        try {
            check(secret.size == 32)
            return mapOf("directory" to directory.path,
                "key" to Base64.encodeToString(secret, Base64.NO_WRAP))
        } finally { secret.fill(0) }
    }
}
