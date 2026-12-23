package com.jmcstudyhub.jmc_app_v2

import android.content.Context
import android.content.pm.ApplicationInfo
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
                if (call.method == "appearanceRead" || call.method == "appearanceWrite") {
                    val settings = context.getSharedPreferences("jmc_appearance", Context.MODE_PRIVATE)
                    if (call.method == "appearanceWrite") {
                        val value = call.argument<String>("mode")
                        require(value in setOf("system", "light", "dark"))
                        check(settings.edit().putString("mode", value).commit())
                        result.success(null)
                    } else {
                        val value = settings.getString("mode", null) ?: run {
                            val install = context.packageManager.getPackageInfo(context.packageName, 0)
                            val initial = if (install.lastUpdateTime > install.firstInstallTime) "light" else "system"
                            check(settings.edit().putString("mode", initial).commit())
                            initial
                        }
                        result.success(value)
                    }
                    return@setMethodCallHandler
                }
                val quiz = call.method.startsWith("quiz")
                val slot = if (quiz && call.argument<String>("environment") == "productionQuiz") productionQuizSlot(
                    context,
                    call.argument<Number>("student")?.toLong(),
                    call.argument<Number>("quiz")?.toLong()
                ) else if (quiz) quizSlot(
                    context,
                    call.argument<Int>("student"),
                    call.argument<Int>("quiz"),
                    call.argument<Boolean>("readinessFixture") == true
                ) else if (call.method.startsWith("mtp")) mtpSlot(
                    context,
                    call.argument<Int>("student"),
                    call.argument<Int>("test"),
                    call.argument<Boolean>("readinessFixture") == true,
                    call.argument<String>("environment")
                ) else slot(
                    context,
                    call.argument<String>("environment"),
                    call.argument<String>("origin")
                )
                when (call.method) {
                    "read", "quizRead", "mtpRead" -> result.success(read(slot))
                    "mtpInspect" -> {
                        require(call.argument<String>("environment") == null &&
                            call.argument<Boolean>("readinessFixture") != true)
                        result.success(read(slot, inspect = true))
                    }
                    "write", "quizWrite", "mtpWrite" -> {
                        write(slot, requireNotNull(call.argument<String>("payload")))
                        result.success(null)
                    }
                    "remove", "quizRemove", "mtpRemove" -> {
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

    private data class Slot(val alias: String, val file: AtomicFile, val maxBytes: Int = maxPayloadBytes)

    private fun productionQuizSlot(context: Context, student: Long?, quiz: Long?): Slot {
        require(context.packageName == "com.jmcstudyhub.jmc_app_v2.authenticated" &&
            student != null && student > 0 &&
            quiz != null && quiz in 1L..9999999999L)
        val alias = "jmc.quiz.v2.production.jmcstudyhub.com.$student.$quiz"
        return Slot(alias, AtomicFile(File(context.noBackupFilesDir, alias)), 393216)
    }

    private fun mtpSlot(context: Context, student: Int?, test: Int?, readinessFixture: Boolean, environment: String?): Slot {
        require(student != null && student > 0 && test != null && test > 0)
        val realm = when (environment) {
            "productionMtp" -> {
                require(context.packageName == "com.jmcstudyhub.jmc_app_v2.authenticated" && !readinessFixture)
                "production.jmcstudyhub.com"
            }
            null -> {
                require(context.packageName.endsWith(".local") &&
                    (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0)
                "controlledLocal.jmc-dev.local"
            }
            else -> throw IllegalArgumentException("Unknown examination environment.")
        }
        val suffix = if (readinessFixture) ".readiness-fixture" else ""
        val alias = "jmc.mtp.v1.$realm.$student.$test$suffix"
        return Slot(alias, AtomicFile(File(context.noBackupFilesDir, alias)), 131072)
    }

    private fun quizSlot(context: Context, student: Int?, quiz: Int?, readinessFixture: Boolean): Slot {
        require(context.packageName.endsWith(".local") &&
            (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0 &&
            ((student == 8988 && quiz == 26553) ||
                (student == 8997 && quiz != null && quiz > 0 && !readinessFixture)))
        val suffix = if (readinessFixture) ".readiness-fixture" else ""
        val alias = "jmc.quiz.v1.controlledLocal.jmc-dev.local.$student.$quiz$suffix"
        return Slot(alias, AtomicFile(File(context.noBackupFilesDir, alias)), 16384)
    }

    private fun slot(context: Context, environment: String?, origin: String?): Slot {
        val endpoint = URI(requireNotNull(origin))
        require(endpoint.scheme == "https" && endpoint.host != null &&
            endpoint.rawPath.isEmpty() && endpoint.rawUserInfo == null &&
            endpoint.rawQuery == null && endpoint.rawFragment == null &&
            (endpoint.port == -1 || endpoint.port in 1..65535))
        require(when (environment) {
            "controlledLocal" -> context.packageName.endsWith(".local") &&
                origin == "https://jmc-dev.local"
            "localMtp" -> context.packageName.endsWith(".local") &&
                (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0 &&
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
    private fun read(slot: Slot, inspect: Boolean = false): String? {
        val base = slot.file.baseFile
        if (inspect && (File("${base.path}.bak").exists() || File("${base.path}.new").exists())) {
            throw IOException("Secure session has an incomplete atomic write.")
        }
        val encrypted = try {
            (if (inspect) base.inputStream() else slot.file.openRead()).use { input ->
                val size = input.channel.size()
                if (size !in (ivBytes + tagBytes + 1).toLong()..
                    (ivBytes + tagBytes + slot.maxBytes).toLong()
                ) throw IOException("Invalid secure session size.")
                ByteArray(size.toInt()).also {
                    java.io.DataInputStream(input).readFully(it)
                }
            }
        } catch (failure: FileNotFoundException) {
            if (base.exists()) throw failure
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
            require(plaintext.size in 1..slot.maxBytes)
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
