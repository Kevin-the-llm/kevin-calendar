package io.github.kevin_the_llm.kevincalendar

import java.time.DateTimeException
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import org.json.JSONObject

/** An event or a task as a widget shows it, with the words from Dart. */
data class WidgetEntry(
    val title: String,
    /** The time, and the place if there is one. */
    val details: String,
    /** A name from lib/ui/event_colours.dart, or a mixed one like #C2185B. */
    val colour: String,
    /** Null for a task, whose day opens instead. */
    val eventId: String?,
    /** What Dart finds the event with, in milliseconds since 1970. */
    val start: Long,
    /** A whole day or longer. */
    val isLong: Boolean,
    val firstDay: LocalDate,
    val dayAfter: LocalDate,
    /** On the person's clock. */
    val overAt: LocalDateTime,
) {
    fun isOn(day: LocalDate): Boolean = day >= firstDay && day < dayAfter

    companion object {
        fun fromJson(json: JSONObject) = WidgetEntry(
            title = json.getString("title"),
            details = json.getString("details"),
            colour = json.getString("colour"),
            eventId = if (json.isNull("event_id")) null else json.getString("event_id"),
            start = json.getLong("start"),
            isLong = json.getBoolean("is_long"),
            firstDay = LocalDate.parse(json.getString("first_day")),
            dayAfter = LocalDate.parse(json.getString("day_after")),
            overAt = LocalDateTime.parse(json.getString("over_at")),
        )
    }
}

/** The days that the widgets show, as Dart wrote them (lib/platform/home_widgets.dart). */
class WidgetCalendar(
    val timeZone: ZoneId,
    /** A setting: monday, saturday or sunday. */
    val weekStart: String,
    val firstMonth: LocalDate,
    val monthAfter: LocalDate,
    /** The earliest first. */
    val entries: List<WidgetEntry>,
) {
    /** The time on the person's clock. */
    fun now(): LocalDateTime = LocalDateTime.now(timeZone)

    /** What is on [day], with what takes the whole day first. */
    fun entriesOn(day: LocalDate): List<WidgetEntry> {
        val onThisDay = entries.filter { it.isOn(day) }
        return onThisDay.filter { it.isLong } + onThisDay.filter { !it.isLong }
    }

    companion object {
        fun parse(text: String): WidgetCalendar {
            val json = JSONObject(text)
            val entries = json.getJSONArray("entries")
            return WidgetCalendar(
                timeZone = readZone(json.getString("time_zone")),
                weekStart = json.getString("week_start"),
                firstMonth = LocalDate.parse(json.getString("first_month")),
                monthAfter = LocalDate.parse(json.getString("month_after")),
                entries = List(entries.length()) { WidgetEntry.fromJson(entries.getJSONObject(it)) },
            )
        }

        /** An old phone may not know a new zone. Its own is better than no widgets. */
        private fun readZone(name: String): ZoneId = try {
            ZoneId.of(name)
        } catch (error: DateTimeException) {
            ZoneId.systemDefault()
        }
    }
}
