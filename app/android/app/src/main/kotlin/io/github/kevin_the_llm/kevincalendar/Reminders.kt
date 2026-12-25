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
    private val notes = context.getSharedPreferences("reminders", Context.MODE_PRIVATE)

    /** Takes a new list from Dart in place of the old one. */
    fun plan(reminders: List<Reminder>) = synchronized(LOCK) {
        box.write(PLANNED, Reminder.writeList(reminders))
        ring()
    }

    /** Shows what is due, and sets the alarm for the next. */
    fun ring() = synchronized(LOCK) {
        val now = System.currentTimeMillis()
        // Without a note this is the first list, and nothing was missed.
        val rungUntil = notes.getLong(RUNG_UNTIL, now)
        val planned = Reminder.readList(box.read(PLANNED))
        for (reminder in planned) {
            val isDue = reminder.at > rungUntil && reminder.at <= now
            if (isDue && !reminder.isOver(now)) notifier.show(reminder)
        }
        val snoozed = Reminder.readList(box.read(SNOOZED))
        val stillSnoozed = snoozed.filter { it.at > now }
        for (reminder in snoozed) {
            if (reminder.at <= now) notifier.show(reminder)
        }
        if (stillSnoozed.size != snoozed.size) box.write(SNOOZED, Reminder.writeList(stillSnoozed))
        notes.edit().putLong(RUNG_UNTIL, now).commit()
        setAlarm((planned + stillSnoozed).map { it.at }.filter { it > now }.minOrNull())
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
        notes.edit().clear().commit()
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

        /** Everything up to this time has rung. */
        private const val RUNG_UNTIL = "rung_until"
        private const val SNOOZE_MILLIS = 10 * 60 * 1000L
    }
}
