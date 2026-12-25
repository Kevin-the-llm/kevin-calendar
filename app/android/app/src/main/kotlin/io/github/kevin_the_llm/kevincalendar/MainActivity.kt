package io.github.kevin_the_llm.kevincalendar

import android.content.Context
import android.content.Intent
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
        if (savedInstanceState == null && !isFromHistory) openEventOf(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        openEventOf(intent)
    }

    override fun onDestroy() {
        if (CalendarEngine.bridge.activity === this) CalendarEngine.bridge.activity = null
        super.onDestroy()
    }

    /** Opens the event of a reminder that was tapped. Dart ignores unknown ones. */
    private fun openEventOf(intent: Intent) {
        val eventId = intent.getStringExtra(EXTRA_EVENT_ID) ?: return
        CalendarEngine.bridge.openEvent(eventId, intent.getLongExtra(EXTRA_START, 0))
    }

    companion object {
        const val EXTRA_EVENT_ID = "event_id"
        const val EXTRA_START = "start"
    }
}
