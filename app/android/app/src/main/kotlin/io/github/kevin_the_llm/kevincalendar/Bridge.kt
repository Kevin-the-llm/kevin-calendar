package io.github.kevin_the_llm.kevincalendar

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/** Answers the calls from Dart (lib/platform/). */
class Bridge(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val mainThread = Handler(Looper.getMainLooper())
    private val diskThread = Executors.newSingleThreadExecutor()
    private val vault = Vault(context)
    private val sealedBox = SealedBox(context)

    init {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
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
                sealedBox.clear()
                null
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
