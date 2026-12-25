package io.github.kevin_the_llm.kevincalendar

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Settings

/** Whether the app may show notifications. Android 13 and newer ask the person. */
class Notices(private val context: Context) {
    private val notes = context.getSharedPreferences("notices", Context.MODE_PRIVATE)

    /** One of the names of NoticeState in lib/platform/notices.dart. */
    fun state(): String {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (manager.areNotificationsEnabled()) return "on"
        val asksInApp = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU
        return if (asksInApp && !notes.getBoolean(WAS_ASKED, false)) "canAsk" else "blocked"
    }

    /** Shows Android's question the first time, and after that its settings. */
    fun ask(activity: Activity) {
        if (state() == "canAsk") {
            notes.edit().putBoolean(WAS_ASKED, true).apply()
            activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 0)
            return
        }
        val settings = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
            .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
        activity.startActivity(settings)
    }

    companion object {
        private const val WAS_ASKED = "was_asked"
    }
}
