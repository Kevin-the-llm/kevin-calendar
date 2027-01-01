package io.github.kevin_the_llm.kevincalendar

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.RemoteException
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone
import java.util.concurrent.Executors
import kotlin.concurrent.thread
import org.json.JSONObject

/** Answers the calls from Dart (lib/platform/), and calls Dart. */
class Bridge(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val mainThread = Handler(Looper.getMainLooper())
    private val diskThread = Executors.newSingleThreadExecutor()
    private val vault = Vault(context)
    private val sealedBox = SealedBox(context)
    private val reminders = Reminders(context)
    private val homeWidgets = HomeWidgets(context)
    private val notices = Notices(context)
    private val printer = PagePrinter()
    private val channel = MethodChannel(messenger, CHANNEL)

    val files = CalendarFiles(context)
    val googleAccess = GoogleAccess(context)

    /** The screen, or null while there is none. */
    var activity: Activity? = null

    init {
        channel.setMethodCallHandler(this)
    }

    /** Opens the event that starts at [start], in milliseconds since 1970. */
    fun openEvent(eventId: String, start: Long) {
        channel.invokeMethod("openEvent", mapOf("event_id" to eventId, "start" to start))
    }

    /** Opens a day, like 2026-12-25. */
    fun openDay(day: String) = channel.invokeMethod("openDay", day)

    /** Opens the editor for a new event. */
    fun createEvent() = channel.invokeMethod("createEvent", null)

    /** Opens the editor for an event from Kevin Email. [link] is what comes after
     * "kevincalendar:" in its address. */
    fun openLink(link: String) {
        channel.invokeMethod("openLink", link)
    }

    /** Opens the import for a file that another app shared. Dart gets null for
     * one that can't be read. */
    fun openFile(place: Uri) {
        diskThread.execute {
            val file = try {
                files.read(place)
            } catch (error: Exception) {
                Log.w(TAG, "A shared file can't be read: ${error.javaClass.simpleName}")
                null
            }
            mainThread.post { channel.invokeMethod("openFile", file) }
        }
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
                homeWidgets.draw()
                null
            }
            "planReminders" -> answerFromDisk(result) {
                reminders.plan(remindersIn(call))
                SyncJob.start(context)
                null
            }
            "showOnWidgets" -> answerFromDisk(result) {
                homeWidgets.show(call.argument<String>("calendar")!!)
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
            "takeCrashNotes" -> answerFromDisk(result) { CrashNotes(context).take() }
            "deviceFacts" -> answerFromDisk(result) { describeDevice() }
            "chooseFile" -> chooseFile(result)
            "saveFile" -> saveFile(call, result)
            "printPage" -> printPage(call, result)
            "openKevinTasks" -> result.success(openKevinTasks(call.argument<String>("website")))
            "openWebsite" -> result.success(openWebsite(call.argument<String>("address")!!))
            "openPlace" -> result.success(openPlace(call.argument<String>("place")!!))
            "timeZone" -> result.success(describeTimeZone())
            "tellKevinTasks" -> {
                tellKevinTasks()
                result.success(null)
            }
            "askGoogleForCode" -> askGoogleForCode(call, result)
            else -> result.notImplemented()
        }
    }

    /** Opens the app if this phone has it, and else its website. Answers whether
     * one of them opened. */
    private fun openKevinTasks(website: String?): Boolean {
        var intent = context.packageManager.getLaunchIntentForPackage(KEVIN_TASKS)
        if (intent == null && website != null) {
            intent = Intent(Intent.ACTION_VIEW, Uri.parse(website))
        }
        return intent != null && openScreen(intent)
    }

    /** Opens a web address in the browser, or in the app that owns the site.
     * Another kind of address could start any app on the phone. */
    private fun openWebsite(address: String): Boolean {
        val link = Uri.parse(address)
        if (link.scheme != "https" && link.scheme != "http") return false
        return openScreen(Intent(Intent.ACTION_VIEW, link).addCategory(Intent.CATEGORY_BROWSABLE))
    }

    /** Lets the phone's maps app look for a place. */
    private fun openPlace(place: String): Boolean =
        openScreen(Intent(Intent.ACTION_VIEW, Uri.parse("geo:0,0?q=" + Uri.encode(place))))

    /** Opens a screen of another app. Answers whether there is one. */
    private fun openScreen(intent: Intent): Boolean {
        val screen = activity ?: return false
        return try {
            screen.startActivity(intent)
            true
        } catch (error: ActivityNotFoundException) {
            false
        }
    }

    /** Kevin Tasks gets its news from home now, so that its reminders ring at the new
     * times. It can take seconds, so nobody waits for it. */
    private fun tellKevinTasks() {
        val resolver = context.contentResolver
        thread {
            try {
                // "Unstable": with the plain client, a crash there would end this app too.
                resolver.acquireUnstableContentProviderClient(KEVIN_TASKS_SYNC)
                    ?.use { it.call("sync", null, null) }
            } catch (error: RemoteException) {
                Log.w(TAG, "Kevin Tasks stopped while it got its news")
            } catch (error: RuntimeException) {
                // It is signed with another key, or failed.
                Log.w(TAG, "Kevin Tasks did not get its news: ${error.javaClass.simpleName}")
            }
        }
    }

    private fun chooseFile(result: MethodChannel.Result) {
        val screen = activity ?: return result.success(null)
        files.choose(screen) { place ->
            if (place == null) result.success(null) else answerFromDisk(result) { files.read(place) }
        }
    }

    /** Answers whether the file is saved. */
    private fun saveFile(call: MethodCall, result: MethodChannel.Result) {
        val screen = activity ?: return result.success(false)
        val bytes = call.argument<ByteArray>("bytes")!!
        files.choosePlace(screen, nameIn(call)) { place ->
            if (place == null) {
                result.success(false)
            } else {
                answerFromDisk(result) {
                    files.write(place, bytes)
                    true
                }
            }
        }
    }

    /** Answers whether the print window is open. */
    private fun printPage(call: MethodCall, result: MethodChannel.Result) {
        val screen = activity ?: return result.success(false)
        val title = call.argument<String>("title")!!
        val html = call.argument<String>("html")!!
        val isWide = call.argument<Boolean>("isWide")!!
        try {
            printer.print(screen, title, html, isWide) { result.success(true) }
        } catch (error: RuntimeException) {
            // A phone can be without the part of Android that draws web pages.
            answerFailure(result, error)
        }
    }

    /** Answers a one-time code, or null when the person said no. */
    private fun askGoogleForCode(call: MethodCall, result: MethodChannel.Result) {
        val screen = activity ?: return result.success(null)
        val clientId = call.argument<String>("clientId")!!
        val alwaysAsks = call.argument<Boolean>("alwaysAsks")!!
        googleAccess.askForCode(screen, clientId, alwaysAsks, object : GoogleAccess.Listener {
            override fun onCode(code: String?) = result.success(code)

            override fun onFailure(error: Exception) = answerFailure(result, error)
        })
    }

    private fun describeDevice(): Map<String, String> {
        val app = context.packageManager.getPackageInfo(context.packageName, 0)
        return mapOf(
            "app_version" to (app.versionName ?: "unknown"),
            "platform" to "android ${Build.VERSION.RELEASE} ${Build.MODEL}",
        )
    }

    private fun describeTimeZone(): Map<String, Any> {
        val timeZone = TimeZone.getDefault()
        return mapOf(
            "name" to timeZone.id,
            "offset_milliseconds" to timeZone.getOffset(System.currentTimeMillis()),
        )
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
                mainThread.post { answerFailure(result, error) }
            }
        }
    }

    /** Tells Dart that a call failed. */
    private fun answerFailure(result: MethodChannel.Result, error: Exception) {
        // The class name only: the message could hold private data.
        val errorName = error.javaClass.simpleName
        Log.w(TAG, "A call from Dart failed: $errorName")
        result.error("platform", errorName, null)
    }

    companion object {
        private const val TAG = "KevinCalendar"
        private const val KEVIN_TASKS = "io.github.kevin_the_llm.kevintasks"

        // SyncProvider.kt in the kevin-tasks repo answers there.
        private const val KEVIN_TASKS_SYNC = "$KEVIN_TASKS.sync"
        private const val CHANNEL = "io.github.kevin_the_llm.kevincalendar/platform"
    }
}
