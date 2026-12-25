package io.github.kevin_the_llm.kevincalendar

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.os.Build

/**
 * The phone's list of reminders, and the one alarm for the next of them. It
 * works without Dart, so reminders ring with the app closed and home out of
 * reach. The lists are sealed. Call it off the main thread, because it reads
 * files.
 */
class Reminders(private val context: Context) {
    private val box = SealedBox(context)
    private val notifier = ReminderNotifier(context)

    /** Takes a new list from Dart in place of the old one. */
    fun plan(reminders: List<Reminder>) = synchronized(LOCK) {
        box.write(PLANNED, Reminder.writeList(reminders))
        ring()
    }

    /** Shows what is due, and sets the alarm for the next. */
    fun ring() = synchronized(LOCK) {
        val now = System.currentTimeMillis()
        val planned = Reminder.readList(box.read(PLANNED))
        ringPlanned(planned, now)
        val snoozed = Reminder.readList(box.read(SNOOZED))
        val stillSnoozed = snoozed.filter { it.at > now }
        for (reminder in snoozed) {
            if (reminder.at <= now) notifier.show(reminder)
        }
        if (stillSnoozed.size != snoozed.size) box.write(SNOOZED, Reminder.writeList(stillSnoozed))
        setAlarm((planned + stillSnoozed).map { it.at }.filter { it > now }.minOrNull())
    }

    /**
     * Shows each planned reminder that is due once. A new event can bring one
     * that was due a moment ago, so the time of the last ring says nothing.
     */
    private fun ringPlanned(planned: List<Reminder>, now: Long) {
        val rung = Reminder.readList(box.read(RUNG))
        val rungKeys = rung.map { it.key }.toSet()
        val due = planned.filter { it.at <= now && !it.isOver(now) && it.key !in rungKeys }
        for (reminder in due) notifier.show(reminder)
        // One whose event is over never rings, so it can be forgotten.
        val stillRung = (rung + due).filter { !it.isOver(now) }
        if (stillRung != rung) box.write(RUNG, Reminder.writeList(stillRung))
    }

    /** Shows a reminder again in ten minutes. */
    fun snooze(reminder: Reminder) = synchronized(LOCK) {
        notifier.cancel(reminder.key)
        val later = reminder.copy(at = System.currentTimeMillis() + SNOOZE_MILLIS)
        val others = Reminder.readList(box.read(SNOOZED)).filter { it.key != reminder.key }
        box.write(SNOOZED, Reminder.writeList(others + later))
        ring()
    }

    /** Forgets everything, for a sign-out. */
    fun clear() = synchronized(LOCK) {
        box.write(PLANNED, null)
        box.write(SNOOZED, null)
        box.write(RUNG, null)
        setAlarm(null)
        notifier.cancelAll()
    }

    private fun setAlarm(at: Long?) {
        val alarms = context.getSystemService(AlarmManager::class.java)
        val alarm = PendingIntent.getBroadcast(
            context, 0, ReminderReceiver.makeRingIntent(context),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        if (at == null) {
            alarms.cancel(alarm)
            return
        }
        // Android 12 lets a person take exact alarms away.
        val canBeExact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarms.canScheduleExactAlarms()
        if (canBeExact) {
            alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, alarm)
        } else {
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, alarm)
        }
    }

    companion object {
        /** The alarm, a button and Dart can all come at the same time. */
        private val LOCK = Any()
        private const val PLANNED = "reminders"
        private const val SNOOZED = "snoozed"

        /** Those that were shown and whose event is not over. */
        private const val RUNG = "rung"
        private const val SNOOZE_MILLIS = 10 * 60 * 1000L
    }
}
