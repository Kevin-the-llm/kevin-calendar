package io.github.kevin_the_llm.kevincalendar

import org.json.JSONArray
import org.json.JSONObject

/** A reminder as Dart planned it (lib/platform/reminder_watch.dart). */
data class Reminder(
    val key: String,
    /** When to ring, in milliseconds since 1970, like the other times. */
    val at: Long,
    val eventId: String,
    val start: Long,
    val end: Long,
    val title: String,
    val text: String,
) {
    /** An event without a length still counts for a while after its start. */
    fun isOver(now: Long): Boolean = maxOf(end, start + ONE_HOUR) <= now

    fun toJson(): JSONObject = JSONObject()
        .put("key", key)
        .put("at", at)
        .put("event_id", eventId)
        .put("start", start)
        .put("end", end)
        .put("title", title)
        .put("text", text)

    companion object {
        private const val ONE_HOUR = 60 * 60 * 1000L

        fun fromJson(json: JSONObject) = Reminder(
            key = json.getString("key"),
            at = json.getLong("at"),
            eventId = json.getString("event_id"),
            start = json.getLong("start"),
            end = json.getLong("end"),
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
