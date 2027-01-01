package io.github.kevin_the_llm.kevincalendar

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import java.time.temporal.TemporalAdjusters

/** The widget with a whole month. */
class MonthWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, widgetIds: IntArray) =
        drawWidgets(context)

    /** A taller widget has room for more events in each day. */
    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        widgetId: Int,
        newOptions: Bundle,
    ) = drawWidgets(context)

    override fun onDeleted(context: Context, widgetIds: IntArray) {
        for (widgetId in widgetIds) PickedMonths(context).forget(widgetId)
    }
}

class MonthDrawing(private val context: Context, private val widgetId: Int) {
    /** Draws it for both ways to hold the phone. [options] has the two heights. */
    fun draw(calendar: WidgetCalendar?, options: Bundle): RemoteViews {
        if (calendar == null) return drawSignedOut(context)
        val heightOnSide = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
        val heightUpright = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
        return RemoteViews(drawMonth(calendar, heightOnSide), drawMonth(calendar, heightUpright))
    }

    private fun drawMonth(calendar: WidgetCalendar, height: Int): RemoteViews {
        val today = calendar.now().toLocalDate()
        val month = findMonth(calendar, today)
        val weeks = listWeeks(month, calendar.weekStart)
        val views = RemoteViews(context.packageName, R.layout.month_widget)
        drawTop(views, calendar, today, month)
        views.removeAllViews(R.id.weekdays)
        for (day in weeks.first()) views.addView(R.id.weekdays, drawWeekday(day))
        views.removeAllViews(R.id.weeks)
        val room = countRoomInDay(height, weeks.size)
        for (week in weeks) {
            val row = RemoteViews(context.packageName, R.layout.month_widget_week)
            for (day in week) {
                row.addView(R.id.week, drawDay(day, month, today, calendar.entriesOn(day), room))
            }
            views.addView(R.id.weeks, row)
        }
        return views
    }

    /** The first day of the month to show. */
    private fun findMonth(calendar: WidgetCalendar, today: LocalDate): LocalDate {
        val picked = PickedMonths(context).of(widgetId, today)
        val isKept = picked != null && picked >= calendar.firstMonth && picked < calendar.monthAfter
        return if (isKept) picked else today.withDayOfMonth(1)
    }

    private fun drawTop(views: RemoteViews, calendar: WidgetCalendar, today: LocalDate, month: LocalDate) {
        views.setTextViewText(R.id.title, monthAndYear(month))
        views.setOnClickPendingIntent(R.id.title, makeAppIntent(context))
        views.setOnClickPendingIntent(R.id.create, makeCreateIntent(context))
        val monthBefore = month.minusMonths(1)
        val monthAfter = month.plusMonths(1)
        drawArrow(views, R.id.earlier, today, monthBefore, isOn = monthBefore >= calendar.firstMonth)
        drawArrow(views, R.id.later, today, monthAfter, isOn = monthAfter < calendar.monthAfter)
    }

    private fun drawArrow(views: RemoteViews, viewId: Int, today: LocalDate, month: LocalDate, isOn: Boolean) {
        views.setViewVisibility(viewId, if (isOn) View.VISIBLE else View.INVISIBLE)
        val pick = WidgetReceiver.makeMonthPick(context, widgetId, today, month)
        views.setOnClickPendingIntent(viewId, pick)
    }

    private fun drawWeekday(day: LocalDate): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.month_widget_weekday)
        views.setTextViewText(R.id.weekday, shortWeekday(day))
        return views
    }

    private fun drawDay(
        day: LocalDate,
        month: LocalDate,
        today: LocalDate,
        entries: List<WidgetEntry>,
        room: Int,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.month_widget_day)
        val isToday = day == today
        val numberId = if (isToday) R.id.number_today else R.id.number
        views.setViewVisibility(R.id.number, if (isToday) View.GONE else View.VISIBLE)
        views.setViewVisibility(R.id.number_today, if (isToday) View.VISIBLE else View.GONE)
        views.setTextViewText(numberId, "${day.dayOfMonth}")
        if (day.month != month.month) {
            views.setInt(R.id.day, "setBackgroundResource", R.color.widget_other_month)
        }
        drawEntries(views, entries, room)
        views.setContentDescription(R.id.day, describe(day, isToday, entries.size))
        views.setOnClickPendingIntent(R.id.day, makeDayIntent(context, day))
        return views
    }

    /** Draws what fits. The last place says how many more there are. */
    private fun drawEntries(views: RemoteViews, entries: List<WidgetEntry>, room: Int) {
        val shownCount = if (entries.size > room) room - 1 else entries.size
        for (entry in entries.take(shownCount)) {
            val chip = RemoteViews(context.packageName, R.layout.month_widget_entry)
            chip.setTextViewText(R.id.entry, entry.title)
            chip.drawColour(context, R.id.entry, listOf(R.id.entry), entry.colour, CORNER_RADIUS)
            views.addView(R.id.entries, chip)
        }
        val hiddenCount = entries.size - shownCount
        if (hiddenCount == 0) return
        val more = RemoteViews(context.packageName, R.layout.month_widget_more)
        more.setTextViewText(R.id.more, "+$hiddenCount")
        views.addView(R.id.entries, more)
    }

    private fun describe(day: LocalDate, isToday: Boolean, entryCount: Int): String {
        val name = if (isToday) "Today, ${fullDay(day)}" else fullDay(day)
        return when (entryCount) {
            0 -> name
            1 -> "$name, 1 event"
            else -> "$name, $entryCount events"
        }
    }

    companion object {
        private const val CORNER_RADIUS = 4f

        /** The heights in the layouts, in dp: what is around the weeks, a day's number, an event. */
        private const val HEIGHT_AROUND_WEEKS = 80
        private const val NUMBER_HEIGHT = 22
        private const val ENTRY_HEIGHT = 15

        /** How many events fit in a day. At least one place, for how many there are. */
        fun countRoomInDay(widgetHeight: Int, weekCount: Int): Int {
            val dayHeight = (widgetHeight - HEIGHT_AROUND_WEEKS) / weekCount
            return maxOf(1, (dayHeight - NUMBER_HEIGHT) / ENTRY_HEIGHT)
        }

        /** The whole weeks that [month] is in. */
        fun listWeeks(month: LocalDate, weekStart: String): List<List<LocalDate>> {
            val firstWeekday = DayOfWeek.valueOf(weekStart.uppercase())
            val firstDay = month.with(TemporalAdjusters.previousOrSame(firstWeekday))
            val dayCount = ChronoUnit.DAYS.between(firstDay, month.plusMonths(1))
            val days = List(dayCount.toInt()) { firstDay.plusDays(it.toLong()) }
            return days.chunked(7) { week -> List(7) { week.first().plusDays(it.toLong()) } }
        }
    }
}
