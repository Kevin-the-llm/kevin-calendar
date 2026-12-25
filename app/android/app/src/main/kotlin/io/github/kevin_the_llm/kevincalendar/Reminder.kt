package io.github.kevin_the_llm.kevincalendar

import org.json.JSONArray
import org.json.JSONObject

/** A reminder as Dart planned it (lib/platform/reminder_watch.dart). */
data class Reminder(
    val key: String,
    /** When to ring, in milliseconds since 1970, like the other times. */
    val at: Long,
    val eventId: String,
    /** What Dart finds the event with. For an all-day event it is no moment. */
    val start: Long,
    /** From when it is too late to ring. */
    val overAt: Long,
    val title: String,
    val text: String,
) {
    fun isOver(now: Long): Boolean = overAt <= now

    fun toJson(): JSONObject = JSONObject()
        .put("key", key)
        .put("at", at)
        .put("event_id", eventId)
        .put("start", start)
        .put("over_at", overAt)
        .put("title", title)
        .put("text", text)

    companion object {
        fun fromJson(json: JSONObject) = Reminder(
            key = json.getString("key"),
            at = json.getLong("at"),
            eventId = json.getString("event_id"),
            start = json.getLong("start"),
            overAt = json.getLong("over_at"),
            title = json.getString("title"),
            text = json.getString("text"),
        )

        fun readList(text: String?): List<Reminder> {
            if (text == null) return emptyList()
            val array = JSONArray(text)
            return List(array.length()) { index -> fromJson(array.getJSONObject(index)) }
        }

        fun writeList(reminders: List<Reminder>): String {
            val array = JSONArray()
            for (reminder in reminders) array.put(reminder.toJson())
            return array.toString()
        }
    }
}
