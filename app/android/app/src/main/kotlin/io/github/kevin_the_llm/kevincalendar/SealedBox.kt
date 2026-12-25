package io.github.kevin_the_llm.kevincalendar

import android.content.Context
import android.util.AtomicFile
import java.io.File
import java.security.GeneralSecurityException

/** The phone's own copy of the calendar: one sealed file for each name. */
class SealedBox(context: Context) {
    private val folder = File(context.filesDir, "calendar")
    private val sealer = Sealer("kevincalendar-copy")

    /** Null when there is no such file, or when it can't be opened any more. */
    fun read(name: String): String? {
        val file = fileFor(name)
        if (!file.baseFile.exists()) return null
        return try {
            String(sealer.open(file.readFully()), Charsets.UTF_8)
        } catch (error: GeneralSecurityException) {
            null
        }
    }

    /** Saves [text], or deletes the file when it is null. */
    fun write(name: String, text: String?) {
        val file = fileFor(name)
        if (text == null) {
            file.delete()
            return
        }
        folder.mkdirs()
        val sealed = sealer.seal(text.toByteArray(Charsets.UTF_8))
        val stream = file.startWrite()
        stream.write(sealed)
        file.finishWrite(stream)
    }

    fun clear() {
        folder.deleteRecursively()
        sealer.deleteKey()
    }

    private fun fileFor(name: String): AtomicFile {
        // Some names hold an id from the server, and must not leave the folder.
        require(SAFE_NAME.matches(name)) { "Not a file name" }
        return AtomicFile(File(folder, name))
    }

    companion object {
        private val SAFE_NAME = Regex("[A-Za-z0-9_-]{1,100}")
    }
}
