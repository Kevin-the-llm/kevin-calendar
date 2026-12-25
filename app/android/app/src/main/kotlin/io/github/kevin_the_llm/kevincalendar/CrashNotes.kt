package io.github.kevin_the_llm.kevincalendar

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import android.util.Log
import java.io.File

/**
 * Writes down when the app crashes, for the log at the next start (see
 * lib/platform/crashes.dart). It catches Kotlin errors as they happen. Native
 * crashes and "not responding" come from Android's own list.
 */
class CrashNotes(private val context: Context) {
    private val file = File(context.filesDir, "last-crash.txt")
    private val preferences = context.getSharedPreferences("crash-notes", Context.MODE_PRIVATE)

    /** Writes down uncaught errors from now on. Android still closes the app. */
    fun install() {
        val androidHandler = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            try {
                file.writeText(describe(error))
            } catch (writeError: Exception) {
                Log.w(TAG, "A crash can't be written down: ${writeError.javaClass.simpleName}")
            }
            androidHandler?.uncaughtException(thread, error)
        }
    }

    /** What happened since the last call. The first line of each says what it was. */
    fun take(): List<String> {
        val notes = mutableListOf<String>()
        if (file.exists()) {
            notes.add(file.readText())
            file.delete()
        }
        notes.addAll(takeExits())
        return notes
    }

    /** The class names only: an error's message could hold private data. */
    private fun describe(error: Throwable): String {
        val lines = mutableListOf<String>()
        var cause: Throwable? = error
        while (cause != null && lines.size < MOST_LINES) {
            lines.add(cause.javaClass.name)
            cause.stackTrace.mapTo(lines) { "  at $it" }
            cause = cause.cause
        }
        return lines.take(MOST_LINES).joinToString("\n")
    }

    /** Android 11 and later keep a list of why the app ended. */
    private fun takeExits(): List<String> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return emptyList()
        val activityManager = context.getSystemService(ActivityManager::class.java)
        val exits = activityManager.getHistoricalProcessExitReasons(null, 0, MOST_EXITS)
        // The first time, everything until now is old and doesn't matter.
        val now = System.currentTimeMillis()
        val seenUntil = preferences.getLong(SEEN_UNTIL, now)
        preferences.edit().putLong(SEEN_UNTIL, now).apply()
        val newExits = exits.filter { it.timestamp > seenUntil }
        return newExits.mapNotNull { nameOf(it.reason) }
    }

    /** Null for an exit that is no problem. A Kotlin crash is in [file] already. */
    private fun nameOf(reason: Int): String? = when (reason) {
        ApplicationExitInfo.REASON_CRASH_NATIVE -> "native crash"
        ApplicationExitInfo.REASON_ANR -> "not responding"
        else -> null
    }

    private companion object {
        const val TAG = "KevinCalendar"
        const val SEEN_UNTIL = "seen-until"
        const val MOST_LINES = 60
        const val MOST_EXITS = 10
    }
}
