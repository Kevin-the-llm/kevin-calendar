package io.github.kevin_the_llm.kevincalendar

import android.app.Activity
import android.content.Context
import android.content.Intent
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.AuthorizationResult
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.common.api.CommonStatusCodes
import com.google.android.gms.common.api.Scope

/**
 * Asks Google Play services for a one-time code to read calendars. Only the home server can use the
 * code, together with its own secret. So this app can't import with a server that has no such secret.
 */
class GoogleAccess(private val context: Context) {
    /** What a caller hears: a code, or null when the person said no. */
    interface Listener {
        fun onCode(code: String?)

        fun onFailure(error: Exception)
    }

    /** Waits for Google's window. */
    private var waiting: Listener? = null

    /**
     * Gets a code for the server whose client at Google is [clientId]. Google shows its window only
     * when it has to ask the person, or with [alwaysAsks].
     */
    fun askForCode(activity: Activity, clientId: String, alwaysAsks: Boolean, listener: Listener) {
        val request = AuthorizationRequest.builder()
            .setRequestedScopes(listOf(Scope(READ_CALENDARS)))
            .requestOfflineAccess(clientId, alwaysAsks)
            // The mail that the person allowed Kevin Email must not come along.
            .setOptOutIncludingGrantedScopes(true)
            .build()
        Identity.getAuthorizationClient(activity).authorize(request)
            .addOnSuccessListener { result -> answerOrAsk(activity, result, listener) }
            .addOnFailureListener { error -> listener.onFailure(error) }
    }

    private fun answerOrAsk(activity: Activity, result: AuthorizationResult, listener: Listener) {
        val question = result.pendingIntent
        if (!result.hasResolution() || question == null) {
            answerCode(result, listener)
            return
        }
        waiting?.onCode(null)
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
            listener.onCode(null)
            return
        }
        try {
            val result = Identity.getAuthorizationClient(context).getAuthorizationResultFromIntent(data)
            answerCode(result, listener)
        } catch (error: ApiException) {
            if (error.statusCode == CommonStatusCodes.CANCELED) {
                listener.onCode(null)
            } else {
                listener.onFailure(error)
            }
        }
    }

    /** Google also gives this phone a token. It stays unused, whatever the server says. */
    private fun answerCode(result: AuthorizationResult, listener: Listener) {
        val code = result.serverAuthCode
        if (code == null) {
            listener.onFailure(IllegalStateException("Google gave no code"))
        } else {
            listener.onCode(code)
        }
    }

    companion object {
        private const val REQUEST = 7002
        private const val READ_CALENDARS = "https://www.googleapis.com/auth/calendar.readonly"
    }
}
