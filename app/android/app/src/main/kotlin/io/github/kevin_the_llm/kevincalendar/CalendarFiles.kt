package io.github.kevin_the_llm.kevincalendar

import android.app.Activity
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import java.io.ByteArrayOutputStream
import java.io.IOException

/**
 * Files that the person chooses, saves, or shares from another app.
 * Android's own file windows give access to the one file only, so the app needs
 * no permission for it.
 */
class CalendarFiles(private val context: Context) {
    /** Waits for the file window. Gets the place, or null when they went back. */
    private var whenPicked: ((Uri?) -> Unit)? = null

    /** Lets the person choose a file. */
    fun choose(activity: Activity, whenPicked: (Uri?) -> Unit) {
        // Many apps don't know the type of an .ics file, so every file can be chosen.
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
        ask(activity, intent, whenPicked)
    }

    /** Lets the person say where a file with this name goes. */
    fun choosePlace(activity: Activity, name: String, whenPicked: (Uri?) -> Unit) {
        // With a wrong type, Android adds the ending of that type to the name.
        val ending = name.substringAfterLast('.', "").lowercase()
        val type = if (ending == "ics") "text/calendar" else typeOf(ending)
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType(type)
            .putExtra(Intent.EXTRA_TITLE, name)
        ask(activity, intent, whenPicked)
    }

    private fun typeOf(ending: String): String =
        MimeTypeMap.getSingleton().getMimeTypeFromExtension(ending) ?: "application/octet-stream"

    private fun ask(activity: Activity, intent: Intent, whenPicked: (Uri?) -> Unit) {
        this.whenPicked?.invoke(null)
        this.whenPicked = whenPicked
        activity.startActivityForResult(intent, REQUEST)
    }

    /** What MainActivity hears when the file window closes. */
    fun onActivityResult(request: Int, result: Int, data: Intent?) {
        if (request != REQUEST) return
        val place = if (result == Activity.RESULT_OK) data?.data else null
        whenPicked?.invoke(place)
        whenPicked = null
    }

    /** Returns the name and bytes of a file. Throws when it can't be read. */
    fun read(place: Uri): Map<String, Any> {
        // Another app must not make this one read its own private files.
        if (place.scheme != ContentResolver.SCHEME_CONTENT) throw IOException("not a shared file")
        val bytes = ByteArrayOutputStream()
        val input = context.contentResolver.openInputStream(place) ?: throw IOException("no file")
        input.use {
            val buffer = ByteArray(BUFFER_BYTES)
            while (true) {
                val count = it.read(buffer)
                if (count < 0) break
                bytes.write(buffer, 0, count)
                if (bytes.size() > MOST_BYTES) throw IOException("too large")
            }
        }
        return mapOf("name" to nameOf(place), "bytes" to bytes.toByteArray())
    }

    fun write(place: Uri, bytes: ByteArray) {
        // "wt" also empties a longer file that was there.
        val output = context.contentResolver.openOutputStream(place, "wt") ?: throw IOException("no file")
        output.use { it.write(bytes) }
    }

    private fun nameOf(place: Uri): String {
        val columns = arrayOf(OpenableColumns.DISPLAY_NAME)
        context.contentResolver.query(place, columns, null, null, null)?.use {
            if (it.moveToFirst()) return it.getString(0) ?: ""
        }
        return ""
    }

    companion object {
        private const val REQUEST = 7001
        private const val BUFFER_BYTES = 64 * 1024

        /** The most that home takes. */
        private const val MOST_BYTES = 10 * 1024 * 1024
    }
}
