package io.github.kevin_the_llm.kevincalendar

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/** The screen. It borrows the app's one Flutter engine. */
class MainActivity : FlutterActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine = CalendarEngine.get(context)

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        CalendarEngine.bridge.activity = this
        // From the list of recent apps the intent is an old one.
        val isFromHistory = (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
        if (savedInstanceState == null && !isFromHistory) openWhatIsIn(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        openWhatIsIn(intent)
    }

    @Deprecated("Android's newer way needs a library that the app doesn't have.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        CalendarEngine.bridge.files.onActivityResult(requestCode, resultCode, data)
        CalendarEngine.bridge.googleAccess.onActivityResult(requestCode, data)
    }

    override fun onDestroy() {
        if (CalendarEngine.bridge.activity === this) CalendarEngine.bridge.activity = null
        super.onDestroy()
    }

    private fun openWhatIsIn(intent: Intent) {
        openEventOf(intent)
        intent.getStringExtra(EXTRA_DAY)?.let { CalendarEngine.bridge.openDay(it) }
        if (intent.action == CREATE_EVENT) CalendarEngine.bridge.createEvent()
        if (openLinkIn(intent)) return
        val file = when (intent.action) {
            Intent.ACTION_SEND -> sharedFileOf(intent)
            Intent.ACTION_VIEW -> intent.data
            else -> null
        }
        if (file != null) CalendarEngine.bridge.openFile(file)
    }

    /** Opens the editor for an event from Kevin Email. Returns false for another
     * kind of address, such as a file. */
    private fun openLinkIn(intent: Intent): Boolean {
        val address = intent.data ?: return false
        if (intent.action != Intent.ACTION_VIEW || address.scheme != LINK_SCHEME) return false
        CalendarEngine.bridge.openLink(address.encodedSchemeSpecificPart)
        return true
    }

    /** The newer call for this only exists from Android 13 on. */
    @Suppress("DEPRECATION")
    private fun sharedFileOf(intent: Intent): Uri? = intent.getParcelableExtra(Intent.EXTRA_STREAM)

    /** Opens the event of a reminder or a widget that was tapped. Dart ignores unknown ones. */
    private fun openEventOf(intent: Intent) {
        val eventId = intent.getStringExtra(EXTRA_EVENT_ID) ?: return
        CalendarEngine.bridge.openEvent(eventId, intent.getLongExtra(EXTRA_START, 0))
    }

    companion object {
        const val EXTRA_EVENT_ID = "event_id"
        const val EXTRA_START = "start"

        /** A day that was tapped in a widget, like 2026-12-25. */
        const val EXTRA_DAY = "day"
        const val CREATE_EVENT = "create event"
        private const val LINK_SCHEME = "kevincalendar"
    }
}
