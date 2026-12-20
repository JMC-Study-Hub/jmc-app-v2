package com.jmcstudyhub.jmc_app_v2

import android.app.Activity
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.credentials.ClearCredentialStateRequest
import androidx.credentials.CredentialManager
import androidx.credentials.CredentialManagerCallback
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.GetCredentialResponse
import androidx.credentials.exceptions.ClearCredentialException
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialException
import androidx.credentials.exceptions.NoCredentialException
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executor

internal class GoogleCredentialBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "jmc/google_credentials")
    private val credentials by lazy { CredentialManager.create(activity.applicationContext) }
    private val main = Executor { activity.runOnUiThread(it) }
    private val handler = Handler(Looper.getMainLooper())
    private var active: Request? = null

    private fun trace(event: String) {
        if (activity.packageName == "com.jmcstudyhub.jmc_app_v2.local") {
            Log.i("JMC_GOOGLE", event)
        }
    }

    // Channel handlers and Credential Manager callbacks are serialized on the UI thread.
    private companion object {
        val audienceFormat = Regex("[0-9]+-[A-Za-z0-9_-]+\\.apps\\.googleusercontent\\.com")
        val nonceFormat = Regex("[A-Za-z0-9_-]+")
        var pickerBusy = false
        var needsClear = false
    }

    private enum class Stage { PRE_CLEAR, PICKER, POST_CLEAR }

    private class Request(val reply: MethodChannel.Result) {
        val cancellation = CancellationSignal()
        var stage = Stage.PRE_CLEAR
        var lostFocus = false
        var token: String? = null
    }

    // Both callbacks and timers run on the main looper. The absolute deadline
    // stays armed even if the picker never presents or never loses focus.
    private val deadline = Runnable { active?.let { expire(it) } }
    private val returnedWithoutResult = Runnable {
        val request = active ?: return@Runnable
        if (request.stage == Stage.PICKER && activity.hasWindowFocus()) expire(request)
    }

    fun onWindowFocusChanged(hasFocus: Boolean) {
        val request = active ?: return
        if (request.stage != Stage.PICKER) return
        handler.removeCallbacks(returnedWithoutResult)
        if (!hasFocus) {
            request.lostFocus = true
        } else if (request.lostFocus) {
            // Play services may die while the picker is open. Allow a normal
            // result to arrive after focus returns before abandoning the proof.
            handler.postDelayed(returnedWithoutResult, 8_000L)
        }
    }

    private fun arm(request: Request, stage: Stage) {
        handler.removeCallbacks(returnedWithoutResult)
        handler.removeCallbacks(deadline)
        request.stage = stage
        handler.postDelayed(deadline, if (stage == Stage.PICKER) 210_000L else 8_000L)
        trace(stage.name)
    }

    private fun expire(request: Request) {
        needsClear = true
        trace("TIMEOUT_" + request.stage.name)
        // Invalidate first. Cancellation itself may synchronously invoke callbacks.
        finish(request, error = "CREDENTIAL_TIMEOUT")
        request.cancellation.cancel()
    }

    init {
        channel.setMethodCallHandler { call, reply ->
            if (call.method != "selectAccount") {
                reply.notImplemented()
            } else {
                val args = call.arguments as? Map<*, *>
                val audience = args?.get("serverClientId") as? String
                val nonce = args?.get("nonce") as? String
                if (audience == null || !audienceFormat.matches(audience) ||
                    nonce == null || !nonceFormat.matches(nonce)
                ) {
                    reply.error("INVALID_REQUEST", null, null)
                } else if (activity.isFinishing || activity.isDestroyed) {
                    reply.error("ACTIVITY_UNAVAILABLE", null, null)
                } else if (pickerBusy) {
                    reply.error("BUSY", null, null)
                } else {
                    val request = Request(reply)
                    pickerBusy = true
                    active = request
                    if (needsClear) {
                        clear(request) { cleared ->
                            if (cleared) select(request, audience, nonce)
                            else finish(request, error = "PROVIDER_UNAVAILABLE")
                        }
                    } else {
                        select(request, audience, nonce)
                    }
                }
            }
        }
    }

    private fun select(request: Request, audience: String, nonce: String) {
        if (activity.isFinishing || activity.isDestroyed) {
            finish(request, error = "ACTIVITY_UNAVAILABLE")
            return
        }
        try {
            arm(request, Stage.PICKER)
            val option = GetSignInWithGoogleOption.Builder(audience)
                .setNonce(nonce)
                .build()
            val credentialRequest = GetCredentialRequest.Builder()
                .addCredentialOption(option)
                .build()
            needsClear = true
            credentials.getCredentialAsync(
                activity, credentialRequest, request.cancellation, main,
                object : CredentialManagerCallback<GetCredentialResponse, GetCredentialException> {
                    override fun onResult(result: GetCredentialResponse) {
                        if (active !== request || request.stage != Stage.PICKER) return
                        val credential = result.credential as? CustomCredential
                        val token = if (credential?.type == GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) {
                            try {
                                GoogleIdTokenCredential.createFrom(credential.data).idToken.takeIf { it.isNotBlank() }
                            } catch (_: Exception) {
                                null
                            }
                        } else {
                            null
                        }
                        finishSelection(request, token, if (token == null) "INVALID_CREDENTIAL" else null)
                    }

                    override fun onError(e: GetCredentialException) {
                        val code = when (e) {
                            is GetCredentialCancellationException -> null
                            is NoCredentialException -> "NO_CREDENTIAL"
                            else -> "PROVIDER_UNAVAILABLE"
                        }
                        finishSelection(request, null, code)
                    }
                },
            )
        } catch (_: Exception) {
            finishSelection(request, null, "PROVIDER_UNAVAILABLE")
        }
    }

    private fun finishSelection(request: Request, token: String?, error: String?) {
        if (active !== request || request.stage != Stage.PICKER) return
        request.token = token
        trace(if (token != null) "CREDENTIAL_RECEIVED" else error ?: "CANCELLED")
        clear(request) { cleared ->
            if (cleared) finish(request, request.token, error)
            else finish(request, error = "PROVIDER_UNAVAILABLE")
        }
    }

    private fun clear(request: Request, completed: (Boolean) -> Unit) {
        val stage = if (request.stage == Stage.PICKER) Stage.POST_CLEAR else Stage.PRE_CLEAR
        arm(request, stage)
        try {
            credentials.clearCredentialStateAsync(
                ClearCredentialStateRequest(), request.cancellation, main,
                object : CredentialManagerCallback<Void?, ClearCredentialException> {
                    override fun onResult(result: Void?) {
                        if (active !== request || request.stage != stage) return
                        trace("CLEARED")
                        needsClear = false
                        completed(true)
                    }

                    override fun onError(e: ClearCredentialException) {
                        if (active === request && request.stage == stage) completed(false)
                    }
                },
            )
        } catch (_: Exception) {
            if (active === request && request.stage == stage) completed(false)
        }
    }

    private fun finish(request: Request, token: String? = null, error: String? = null) {
        if (active !== request) return
        handler.removeCallbacks(returnedWithoutResult)
        handler.removeCallbacks(deadline)
        active = null
        request.token = null
        pickerBusy = false
        trace(if (error != null) "CHANNEL_FAILURE" else "CHANNEL_REPLY")
        if (activity.isFinishing || activity.isDestroyed) {
            request.reply.error("ACTIVITY_UNAVAILABLE", null, null)
        } else if (error != null) {
            request.reply.error(error, null, null)
        } else {
            request.reply.success(token)
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        val request = active ?: return
        finish(request, error = "ACTIVITY_UNAVAILABLE")
        request.cancellation.cancel()
    }
}
