package io.github.kevin_the_llm.kevincalendar

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import java.time.LocalDate

/** The widget with a list of the coming days. */
class ScheduleWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, widgetIds: IntArray) =
        drawWidgets(context)
}

/** The widget without its rows. */
class ScheduleDrawing(private val context: Context) {
    fun draw(calendar: WidgetCalendar?): RemoteViews {
        if (calendar == null) return drawSignedOut(context)
        val views = RemoteViews(context.packageName, R.layout.schedule_widget)
        views.setTextViewText(R.id.title, fullDay(calendar.now().toLocalDate()))
        views.setOnClickPendingIntent(R.id.title, makeAppIntent(context))
        views.setOnClickPendingIntent(R.id.create, makeCreateIntent(context))
        views.setRemoteAdapter(R.id.rows, Intent(context, ScheduleRowsService::class.java))
        views.setPendingIntentTemplate(R.id.rows, makeRowIntent())
        return views
    }

    /** Opens what a row adds to it. Android needs it to be mutable for that. */
    private fun makeRowIntent(): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
            .setAction("open row")
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        val isMutable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
        return PendingIntent.getActivity(context, 0, intent, isMutable or PendingIntent.FLAG_UPDATE_CURRENT)
    }
}

/** One thing on one day. [entry] is null on a day with nothing. */
data class ScheduleRow(val day: LocalDate, val isFirstOfDay: Boolean, val entry: WidgetEntry?)

/** The rows from today on. Today is always there, to say that it is empty. */
fun listScheduleRows(calendar: WidgetCalendar): List<ScheduleRow> {
    val now = calendar.now()
    val today = now.toLocalDate()
    val rows = mutableListOf<ScheduleRow>()
    for (daysAhead in 0 until MOST_DAYS) {
        val day = today.plusDays(daysAhead)
        val entries = calendar.entriesOn(day).filter { it.overAt > now }
        if (entries.isEmpty() && day == today) rows.add(ScheduleRow(day, isFirstOfDay = true, entry = null))
        for ((index, entry) in entries.withIndex()) {
            rows.add(ScheduleRow(day, isFirstOfDay = index == 0, entry))
        }
    }
    return rows.take(MOST_ROWS)
}

private const val MOST_DAYS = 60L
private const val MOST_ROWS = 100

/** Android asks this for the rows of the list, also with the app closed. */
class ScheduleRowsService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory = ScheduleRows(applicationContext)
}

private class ScheduleRows(private val context: Context) : RemoteViewsService.RemoteViewsFactory {
    private var rows = emptyList<ScheduleRow>()
    private var today = LocalDate.MIN

    override fun onCreate() {}

    /** Android calls this off the main thread. */
    override fun onDataSetChanged() {
        val calendar = HomeWidgets(context).readCalendar()
        rows = if (calendar == null) emptyList() else listScheduleRows(calendar)
        today = rows.firstOrNull()?.day ?: LocalDate.MIN
    }

    override fun onDestroy() {}

    override fun getCount(): Int = rows.size

    override fun getViewAt(position: Int): RemoteViews? {
        // The list can have become shorter meanwhile.
        val row = rows.getOrNull(position) ?: return null
        val views = RemoteViews(context.packageName, R.layout.schedule_widget_row)
        drawMonth(views, row, rows.getOrNull(position - 1))
        drawDay(views, row)
        drawEntry(views, row)
        views.setOnClickFillInIntent(R.id.row, makeTap(row))
        return views
    }

    /** Names the month above its first day, but not the one that today is in. */
    private fun drawMonth(views: RemoteViews, row: ScheduleRow, rowBefore: ScheduleRow?) {
        val isNewMonth = rowBefore != null && rowBefore.day.month != row.day.month
        views.setViewVisibility(R.id.month, if (isNewMonth) View.VISIBLE else View.GONE)
        views.setTextViewText(R.id.month, monthAndYear(row.day))
    }

    private fun drawDay(views: RemoteViews, row: ScheduleRow) {
        views.setViewVisibility(R.id.day, if (row.isFirstOfDay) View.VISIBLE else View.INVISIBLE)
        val isToday = row.day == today
        val numberId = if (isToday) R.id.number_today else R.id.number
        views.setViewVisibility(R.id.number, if (isToday) View.GONE else View.VISIBLE)
        views.setViewVisibility(R.id.number_today, if (isToday) View.VISIBLE else View.GONE)
        views.setTextViewText(R.id.weekday, shortWeekday(row.day))
        views.setTextViewText(numberId, "${row.day.dayOfMonth}")
        views.setContentDescription(R.id.day, if (isToday) "Today" else fullDay(row.day))
    }

    private fun drawEntry(views: RemoteViews, row: ScheduleRow) {
        val entry = row.entry
        views.setViewVisibility(R.id.nothing, if (entry == null) View.VISIBLE else View.GONE)
        views.setViewVisibility(R.id.entry, if (entry == null) View.GONE else View.VISIBLE)
        if (entry == null) return
        val textIds = listOf(R.id.entry_title, R.id.entry_details)
        views.drawColour(context, R.id.entry, textIds, entry.colour, CORNER_RADIUS)
        views.setTextViewText(R.id.entry_title, entry.title)
        views.setTextViewText(R.id.entry_details, entry.details)
    }

    /** What a tap opens: the event, or the day when there is none to open. */
    private fun makeTap(row: ScheduleRow): Intent {
        val eventId = row.entry?.eventId
        if (eventId == null) return Intent().putExtra(MainActivity.EXTRA_DAY, "${row.day}")
        return Intent()
            .putExtra(MainActivity.EXTRA_EVENT_ID, eventId)
            .putExtra(MainActivity.EXTRA_START, row.entry.start)
    }

    override fun getLoadingView(): RemoteViews? = null

    override fun getViewTypeCount(): Int = 1

    override fun getItemId(position: Int): Long = position.toLong()

    override fun hasStableIds(): Boolean = false

    companion object {
        private const val CORNER_RADIUS = 12f
    }
}
