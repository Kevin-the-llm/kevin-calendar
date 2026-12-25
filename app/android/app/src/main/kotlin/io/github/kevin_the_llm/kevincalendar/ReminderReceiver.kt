package io.github.kevin_the_llm.kevincalendar

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.util.Log
import kotlin.concurrent.thread
import org.json.JSONObject

/**
 * The alarm, and the buttons on a reminder. It also sets the alarm again after
 * a restart, an update or a change of the clock, because Android forgets it.
 */
class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        val pending = goAsync()
        thread {
            try {
                handle(app, intent)
            } catch (error: Exception) {
                // The class name only: the message could hold a title.
                Log.w("KevinCalendar", "A reminder failed: ${error.javaClass.simpleName}")
            } finally {
                pending.finish()
            }
        }
    }

    private fun handle(context: Context, intent: Intent) {
        val reminder = intent.getStringExtra(EXTRA_REMINDER)?.let { Reminder.fromJson(JSONObject(it)) }
        when {
            reminder == null -> Reminders(context).ring()
            intent.action == SNOOZE -> Reminders(context).snooze(reminder)
            intent.action == DISMISS -> ReminderNotifier(context).cancel(reminder.key)
        }
    }

    companion object {
        const val SNOOZE = "snooze"
        const val DISMISS = "dismiss"
        private const val EXTRA_REMINDER = "reminder"

        fun makeRingIntent(context: Context): Intent =
            Intent(context, ReminderReceiver::class.java).setAction("ring")

        /** The address tells the buttons of two reminders apart. Android ignores extras there. */
        fun makeButtonIntent(context: Context, action: String, reminder: Reminder): Intent =
            Intent(context, ReminderReceiver::class.java)
                .setAction(action)
                .setData(Uri.fromParts("reminder", reminder.key, null))
                .putExtra(EXTRA_REMINDER, reminder.toJson().toString())
    }
}
