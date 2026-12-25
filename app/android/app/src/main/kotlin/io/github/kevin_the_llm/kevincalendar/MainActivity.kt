package io.github.kevin_the_llm.kevincalendar

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        Bridge(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }
}
