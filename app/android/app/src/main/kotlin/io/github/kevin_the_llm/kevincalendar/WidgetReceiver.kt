package io.github.kevin_the_llm.kevincalendar

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import java.time.LocalDate
import kotlin.concurrent.thread

/** The widgets' alarm, a change of the clock, and the arrows of the month widget. */
class WidgetReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val month = intent.getStringExtra(EXTRA_MONTH)
        val today = intent.getStringExtra(EXTRA_TODAY)
        if (month != null && today != null) {
            val widgetId = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, 0)
            PickedMonths(context).pick(widgetId, LocalDate.parse(today), LocalDate.parse(month))
        }
        drawWidgets(context)
    }

    companion object {
        private const val EXTRA_MONTH = "month"
        private const val EXTRA_TODAY = "today"
        private const val FLAGS = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT

        fun makeAlarm(context: Context): PendingIntent {
            val intent = Intent(context, WidgetReceiver::class.java).setAction("alarm")
            return PendingIntent.getBroadcast(context, 0, intent, FLAGS)
        }

        /** Goes to [month] in one month widget. */
        fun makeMonthPick(
            context: Context,
            widgetId: Int,
            today: LocalDate,
            month: LocalDate,
        ): PendingIntent {
            // The action tells the arrows apart. Android ignores extras there.
            val intent = Intent(context, WidgetReceiver::class.java)
                .setAction("show $month")
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
                .putExtra(EXTRA_TODAY, "$today")
                .putExtra(EXTRA_MONTH, "$month")
            return PendingIntent.getBroadcast(context, widgetId, intent, FLAGS)
        }
    }
}

/** Draws the widgets off the main thread. Android waits until it is done. */
fun BroadcastReceiver.drawWidgets(context: Context) {
    val app = context.applicationContext
    val pending = goAsync()
    thread {
        try {
            HomeWidgets(app).draw()
        } catch (error: Exception) {
            // The class name only: the message could hold a title.
            Log.w("KevinCalendar", "A widget failed: ${error.javaClass.simpleName}")
        } finally {
            pending.finish()
        }
    }
}
