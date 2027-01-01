package io.github.kevin_the_llm.kevincalendar

import android.app.AlarmManager
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.util.Log
import java.time.LocalDate
import java.time.LocalDateTime

/**
 * The widgets on the home screen. They are drawn from a sealed file that Dart
 * writes, so they work with the app closed and home out of reach. Call it off
 * the main thread, because it reads files.
 */
class HomeWidgets(private val context: Context) {
    private val box = SealedBox(context)
    private val manager = AppWidgetManager.getInstance(context)

    /** Takes a new calendar from Dart, and draws it. */
    fun show(calendarText: String) {
        box.write(CALENDAR, calendarText)
        draw()
    }

    /** Null when nobody is signed in, and when the file can't be read. */
    fun readCalendar(): WidgetCalendar? {
        val text = box.read(CALENDAR) ?: return null
        return try {
            WidgetCalendar.parse(text)
        } catch (error: Exception) {
            // The class name only: the message could hold a title.
            Log.w("KevinCalendar", "The widgets can't be read: ${error.javaClass.simpleName}")
            null
        }
    }

    /** Draws every widget again. */
    fun draw() = synchronized(LOCK) {
        val scheduleIds = idsOf(ScheduleWidget::class.java)
        val monthIds = idsOf(MonthWidget::class.java)
        if (scheduleIds.isEmpty() && monthIds.isEmpty()) return
        val calendar = readCalendar()
        for (id in scheduleIds) {
            manager.updateAppWidget(id, ScheduleDrawing(context).draw(calendar))
            manager.notifyAppWidgetViewDataChanged(id, R.id.rows)
        }
        for (id in monthIds) {
            val options = manager.getAppWidgetOptions(id)
            manager.updateAppWidget(id, MonthDrawing(context, id).draw(calendar, options))
        }
        if (calendar != null) setAlarm(calendar)
    }

    private fun idsOf(widget: Class<*>): IntArray =
        manager.getAppWidgetIds(ComponentName(context, widget))

    /** Draws again when an event of today is over, and at midnight. */
    private fun setAlarm(calendar: WidgetCalendar) {
        val now = calendar.now()
        var next: LocalDateTime = now.toLocalDate().plusDays(1).atStartOfDay()
        for (entry in calendar.entriesOn(now.toLocalDate())) {
            if (entry.overAt > now && entry.overAt < next) next = entry.overAt
        }
        val at = next.atZone(calendar.timeZone).toInstant().toEpochMilli()
        // Without a wake-up: nobody sees a widget while the phone sleeps.
        context.getSystemService(AlarmManager::class.java)
            .setWindow(AlarmManager.RTC, at, ONE_MINUTE, WidgetReceiver.makeAlarm(context))
    }

    companion object {
        /** Dart, the alarm and a resized widget can all come at the same time. */
        private val LOCK = Any()
        private const val CALENDAR = "widgets"
        private const val ONE_MINUTE = 60 * 1000L
    }
}

/** The month that the person went to in each month widget. */
class PickedMonths(context: Context) {
    private val preferences = context.getSharedPreferences("picked_months", Context.MODE_PRIVATE)

    /** Null is the month that today is in. The next day, a widget is back there. */
    fun of(widgetId: Int, today: LocalDate): LocalDate? {
        val (pickedOn, month) = preferences.getString("$widgetId", null)?.split(" ") ?: return null
        return if (pickedOn == "$today") LocalDate.parse(month) else null
    }

    fun pick(widgetId: Int, today: LocalDate, month: LocalDate) =
        preferences.edit().putString("$widgetId", "$today $month").apply()

    fun forget(widgetId: Int) = preferences.edit().remove("$widgetId").apply()
}
