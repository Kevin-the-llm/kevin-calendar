package io.github.kevin_the_llm.kevincalendar

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import org.json.JSONObject

/** Answers the calls from Dart (lib/platform/), and calls Dart. */
class Bridge(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val mainThread = Handler(Looper.getMainLooper())
    private val diskThread = Executors.newSingleThreadExecutor()
    private val vault = Vault(context)
    private val sealedBox = SealedBox(context)
    private val reminders = Reminders(context)
    private val notices = Notices(context)
    private val channel = MethodChannel(messenger, CHANNEL)

    /** The screen, or null while there is none. */
    var activity: Activity? = null

    init {
        channel.setMethodCallHandler(this)
    }

    /** Opens the event that starts at [start], in milliseconds since 1970. */
    fun openEvent(eventId: String, start: Long) {
        channel.invokeMethod("openEvent", mapOf("event_id" to eventId, "start" to start))
    }

    /** Asks Dart to get what is new at home. Calls [whenDone] whatever comes of it. */
    fun sync(whenDone: () -> Unit) {
        channel.invokeMethod("sync", null, object : MethodChannel.Result {
            override fun success(result: Any?) = whenDone()

            override fun error(code: String, message: String?, details: Any?) = whenDone()

            override fun notImplemented() = whenDone()
        })
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "readSecret" -> answerFromDisk(result) { vault.read(nameIn(call)) }
            "writeSecret" -> answerFromDisk(result) {
                vault.write(nameIn(call), call.argument<String>("value"))
                null
            }
            "readSealed" -> answerFromDisk(result) { sealedBox.read(nameIn(call)) }
            "writeSealed" -> answerFromDisk(result) {
                sealedBox.write(nameIn(call), call.argument<String>("text"))
                null
            }
            "clearSealed" -> answerFromDisk(result) {
                SyncJob.stop(context)
                reminders.clear()
                sealedBox.clear()
                null
            }
            "planReminders" -> answerFromDisk(result) {
                reminders.plan(remindersIn(call))
                SyncJob.start(context)
                null
            }
            // Only the QA test asks this.
            "countShownReminders" -> result.success(ReminderNotifier(context).countShown())
            "noticeState" -> result.success(notices.state())
            "askForNotices" -> {
                activity?.let { notices.ask(it) }
                result.success(null)
            }
            "readPhoneCas" -> answerFromDisk(result) { ServerCa.describe(context) }
            "usePhoneCas" -> answerFromDisk(result) {
                ServerCa.setUsesPhoneCas(context, call.argument<Boolean>("on") == true)
                ServerCa.describe(context)
            }
            else -> result.notImplemented()
        }
    }

    private fun nameIn(call: MethodCall): String = call.argument<String>("name")!!

    private fun remindersIn(call: MethodCall): List<Reminder> {
        val maps = call.argument<List<Map<String, Any>>>("reminders")!!
        return maps.map { Reminder.fromJson(JSONObject(it)) }
    }

    /** Runs [work] off the main thread, because it reads or writes files. */
    private fun answerFromDisk(result: MethodChannel.Result, work: () -> Any?) {
        diskThread.execute {
            try {
                val answer = work()
                mainThread.post { result.success(answer) }
            } catch (error: Exception) {
                // The class name only: the message could hold private data.
                val errorName = error.javaClass.simpleName
                Log.w(TAG, "A call from Dart failed: $errorName")
                mainThread.post { result.error("platform", errorName, null) }
            }
        }
    }

    companion object {
        private const val TAG = "KevinCalendar"
        private const val CHANNEL = "io.github.kevin_the_llm.kevincalendar/platform"
    }
}
