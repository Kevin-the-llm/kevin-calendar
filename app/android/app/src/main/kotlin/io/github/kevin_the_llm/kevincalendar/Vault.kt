package io.github.kevin_the_llm.kevincalendar

import android.content.Context
import android.util.AtomicFile
import java.io.File
import java.security.GeneralSecurityException
import org.json.JSONObject

/**
 * One small sealed file of names and values: the login's renewal key and the
 * server addresses. Never the password.
 */
class Vault(context: Context) {
    private val file = AtomicFile(File(context.filesDir, "secrets"))
    private val sealer = Sealer("kevincalendar-secrets")

    fun read(name: String): String? {
        val secrets = readAll()
        return if (secrets.has(name)) secrets.getString(name) else null
    }

    /** Saves [value], or deletes what was saved when it is null. */
    fun write(name: String, value: String?) {
        val secrets = readAll()
        secrets.put(name, value)
        writeAll(secrets)
    }

    /** Empty when nothing was saved, or when it can't be opened any more. */
    private fun readAll(): JSONObject {
        if (!file.baseFile.exists()) return JSONObject()
        return try {
            JSONObject(String(sealer.open(file.readFully()), Charsets.UTF_8))
        } catch (error: GeneralSecurityException) {
            // The key is gone, or the file was changed: sign in again.
            JSONObject()
        }
    }

    private fun writeAll(secrets: JSONObject) {
        val sealed = sealer.seal(secrets.toString().toByteArray(Charsets.UTF_8))
        val stream = file.startWrite()
        stream.write(sealed)
        file.finishWrite(stream)
    }
}
