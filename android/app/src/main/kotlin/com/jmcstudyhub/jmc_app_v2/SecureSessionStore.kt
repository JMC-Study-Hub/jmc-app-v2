package com.jmcstudyhub.jmc_app_v2

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.net.URI
import java.security.KeyStore
import java.security.MessageDigest
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal const val richPilotPackage = "com.jmcstudyhub.jmc_app_v2.authenticated.richpilot"

internal object SecureSessionStore {
    private const val provider = "AndroidKeyStore"
    private const val ivBytes = 12
    private const val tagBytes = 16
    private const val maxPayloadBytes = 2048

    fun register(context: Context, messenger: BinaryMessenger) {
        MethodChannel(
            messenger,
            "jmc/secure_session",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()
        ).setMethodCallHandler { call, result ->
            try {
                val slot = slot(
                    context,
                    call.argument<String>("environment"),
                    call.argument<String>("origin")
                )
                when (call.method) {
                    "read" -> result.success(read(slot))
                    "write" -> {
                        write(slot, requireNotNull(call.argument<String>("payload")))
                        result.success(null)
                    }
                    "remove" -> {
                        remove(slot)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("SECURE_STORAGE_UNAVAILABLE", "Secure session storage is unavailable.", null)
            }
        }
    }

    private data class Slot(val alias: String, val file: AtomicFile)

    private fun slot(context: Context, environment: String?, origin: String?): Slot {
        val endpoint = URI(requireNotNull(origin))
        require(endpoint.scheme == "https" && endpoint.host != null &&
            endpoint.rawPath.isEmpty() && endpoint.rawUserInfo == null &&
            endpoint.rawQuery == null && endpoint.rawFragment == null &&
            (endpoint.port == -1 || endpoint.port in 1..65535))
        require(when (environment) {
            "controlledLocal" -> context.packageName.endsWith(".local") &&
                origin == "https://jmc-dev.local"
            "remoteAuthenticated" -> (context.packageName.endsWith(".authenticated") ||
                context.packageName == richPilotPackage) &&
                endpoint.host.lowercase() != "www.jmcstudyhub.com" &&
                (endpoint.host.lowercase() != "jmcstudyhub.com" || endpoint.port in setOf(-1, 443))
            else -> false
        })
        val scope = "$environment|${endpoint.host.lowercase()}|${if (endpoint.port == -1) 443 else endpoint.port}"
        val digest = MessageDigest.getInstance("SHA-256").digest(scope.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }
        val alias = "jmc.session.v1.$digest"
        // Android excludes this entire directory from backup and device transfer.
        return Slot(alias, AtomicFile(File(context.noBackupFilesDir, alias)))
    }

    private fun keyStore(): KeyStore = KeyStore.getInstance(provider).apply { load(null) }

    private fun existingKey(slot: Slot): SecretKey? =
        keyStore().getKey(slot.alias, null) as? SecretKey

    private fun generateKey(slot: Slot): SecretKey =
        KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, provider).apply {
            init(
                KeyGenParameterSpec.Builder(
                    slot.alias,
                    KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
                )
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setRandomizedEncryptionRequired(true)
                    .setKeySize(256)
                    .build()
            )
        }.generateKey()

    @Synchronized
    private fun read(slot: Slot): String? {
        val encrypted = try {
            slot.file.openRead().use { input ->
                val size = input.channel.size()
                if (size !in (ivBytes + tagBytes + 1).toLong()..
                    (ivBytes + tagBytes + maxPayloadBytes).toLong()
                ) throw IOException("Invalid secure session size.")
                ByteArray(size.toInt()).also {
                    java.io.DataInputStream(input).readFully(it)
                }
            }
        } catch (failure: FileNotFoundException) {
            if (slot.file.baseFile.exists()) throw failure
            return null
        }
        val key = existingKey(slot) ?: throw IOException("Secure session key unavailable.")
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(tagBytes * 8, encrypted, 0, ivBytes))
        cipher.updateAAD(slot.alias.toByteArray(Charsets.UTF_8))
        val payload = cipher.doFinal(encrypted, ivBytes, encrypted.size - ivBytes)
        return try {
            payload.toString(Charsets.UTF_8)
        } finally {
            payload.fill(0)
        }
    }

    @Synchronized
    private fun write(slot: Slot, payload: String) {
        val plaintext = payload.toByteArray(Charsets.UTF_8)
        val encrypted = try {
            require(plaintext.size in 1..maxPayloadBytes)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, existingKey(slot) ?: generateKey(slot))
            cipher.updateAAD(slot.alias.toByteArray(Charsets.UTF_8))
            check(cipher.iv.size == ivBytes)
            cipher.iv + cipher.doFinal(plaintext)
        } finally {
            plaintext.fill(0)
        }
        val output = slot.file.startWrite()
        try {
            output.write(encrypted)
            output.fd.sync()
            slot.file.finishWrite(output)
        } catch (failure: Exception) {
            slot.file.failWrite(output)
            throw failure
        }
        // AtomicFile may log a failed rename without throwing.
        if (!encrypted.contentEquals(slot.file.readFully())) {
            throw IOException("Secure session write could not be confirmed.")
        }
    }

    @Synchronized
    private fun remove(slot: Slot) {
        val keyRemoved = runCatching { keyStore().deleteEntry(slot.alias) }.isSuccess
        slot.file.delete()
        val base = slot.file.baseFile
        if (!keyRemoved && (base.exists() || File(base.path + ".new").exists() ||
                File(base.path + ".bak").exists())
        ) throw IOException("Secure session removal could not be confirmed.")
    }
}
