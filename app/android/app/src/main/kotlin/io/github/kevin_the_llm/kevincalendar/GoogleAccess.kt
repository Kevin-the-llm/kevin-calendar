package io.github.kevin_the_llm.kevincalendar

import android.app.Activity
import android.content.Context
import android.content.Intent
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.AuthorizationResult
import com.google.android.gms.auth.api.identity.ClearTokenRequest
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.common.api.CommonStatusCodes
import com.google.android.gms.common.api.Scope

/**
 * Asks Google Play services for a token that can only read calendars. Google knows
 * the app by its name and its signing key, so there is no secret in here.
 */
class GoogleAccess(private val context: Context) {
    /** What a caller hears: a token, or null when the person said no. */
    interface Listener {
        fun onToken(token: String?)

        fun onFailure(error: Exception)
    }

    /** Waits for Google's window. */
    private var waiting: Listener? = null

    /** Gets a token. Google shows its window only when it has to ask the person. */
    fun askForToken(activity: Activity, listener: Listener) {
        val request = AuthorizationRequest.builder()
            .setRequestedScopes(listOf(Scope(READ_CALENDARS)))
            .build()
        Identity.getAuthorizationClient(activity).authorize(request)
            .addOnSuccessListener { result -> answerOrAsk(activity, result, listener) }
            .addOnFailureListener { error -> listener.onFailure(error) }
    }

    private fun answerOrAsk(activity: Activity, result: AuthorizationResult, listener: Listener) {
        val question = result.pendingIntent
        if (!result.hasResolution() || question == null) {
            listener.onToken(result.accessToken)
            return
        }
        waiting?.onToken(null)
        waiting = listener
        try {
            activity.startIntentSenderForResult(question.intentSender, REQUEST, null, 0, 0, 0)
        } catch (error: Exception) {
            waiting = null
            listener.onFailure(error)
        }
    }

    /** What MainActivity hears when Google's window closes. */
    fun onActivityResult(request: Int, data: Intent?) {
        if (request != REQUEST) return
        val listener = waiting ?: return
        waiting = null
        // Going back can close the window without an answer.
        if (data == null) {
            listener.onToken(null)
            return
        }
        try {
            val result = Identity.getAuthorizationClient(context).getAuthorizationResultFromIntent(data)
            listener.onToken(result.accessToken)
        } catch (error: ApiException) {
            if (error.statusCode == CommonStatusCodes.CANCELED) {
                listener.onToken(null)
            } else {
                listener.onFailure(error)
            }
        }
    }

    /** Makes the phone forget a token that Google refused. */
    fun forgetToken(token: String, whenDone: (Exception?) -> Unit) {
        val request = ClearTokenRequest.builder().setToken(token).build()
        Identity.getAuthorizationClient(context).clearToken(request)
            .addOnSuccessListener { whenDone(null) }
            .addOnFailureListener { error -> whenDone(error) }
    }

    companion object {
        private const val REQUEST = 7002
        private const val READ_CALENDARS = "https://www.googleapis.com/auth/calendar.readonly"
    }
}
