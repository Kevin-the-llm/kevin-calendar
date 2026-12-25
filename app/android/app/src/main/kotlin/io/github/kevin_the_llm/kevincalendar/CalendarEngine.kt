package io.github.kevin_the_llm.kevincalendar

import android.content.Context
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor

/**
 * The app's one Flutter engine. The screen and the hourly SyncJob both use it,
 * so there is one login and one copy of the calendar. It runs Dart's main(),
 * also when there is no screen. Use it on the main thread only.
 */
object CalendarEngine {
    private var engine: FlutterEngine? = null

    /** The line to Dart, made with the engine. */
    lateinit var bridge: Bridge
        private set

    fun get(context: Context): FlutterEngine {
        engine?.let { return it }
        val app = context.applicationContext
        CrashNotes(app).install()
        val newEngine = FlutterEngine(app)
        bridge = Bridge(app, newEngine.dartExecutor.binaryMessenger)
        newEngine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        engine = newEngine
        return newEngine
    }
}
