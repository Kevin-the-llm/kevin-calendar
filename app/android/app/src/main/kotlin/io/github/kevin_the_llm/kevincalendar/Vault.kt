package io.github.kevin_the_llm.kevincalendar

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import java.io.File
import java.security.GeneralSecurityException
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import org.json.JSONObject

/**
 * One small sealed file of names and values: the login's renewal key and the
 * server addresses. Never the password. Its key is made in Android's key store
 * and can't leave the phone, so a copy of the file is of no use elsewhere.
 */
class Vault(context: Context) {
    private val file = AtomicFile(File(context.filesDir, "secrets"))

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
            JSONObject(String(open(file.readFully()), Charsets.UTF_8))
        } catch (error: GeneralSecurityException) {
            // The key is gone, or the file was changed: sign in again.
            JSONObject()
        }
    }

    private fun writeAll(secrets: JSONObject) {
        val sealed = seal(secrets.toString().toByteArray(Charsets.UTF_8))
        val stream = file.startWrite()
        stream.write(sealed)
        file.finishWrite(stream)
    }

    /** The random IV, then the sealed bytes. */
    private fun seal(plain: ByteArray): ByteArray {
        val cipher = Cipher.getInstance(AES_GCM)
        cipher.init(Cipher.ENCRYPT_MODE, key())
        return cipher.iv + cipher.doFinal(plain)
    }

    private fun open(sealed: ByteArray): ByteArray {
        if (sealed.size < IV_LENGTH) throw GeneralSecurityException("The file was cut short")
        val cipher = Cipher.getInstance(AES_GCM)
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(TAG_BITS, sealed, 0, IV_LENGTH))
        return cipher.doFinal(sealed, IV_LENGTH, sealed.size - IV_LENGTH)
    }

    /** The key, made the first time it is needed. */
    private fun key(): SecretKey {
        val store = KeyStore.getInstance(KEY_STORE)
        store.load(null)
        val savedKey = store.getKey(KEY_NAME, null)
        return if (savedKey is SecretKey) savedKey else makeKey()
    }

    private fun makeKey(): SecretKey {
        val purposes = KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        val description = KeyGenParameterSpec.Builder(KEY_NAME, purposes)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEY_STORE)
        generator.init(description)
        return generator.generateKey()
    }

    companion object {
        private const val KEY_STORE = "AndroidKeyStore"
        private const val KEY_NAME = "kevincalendar-secrets"
        private const val AES_GCM = "AES/GCM/NoPadding"
        private const val IV_LENGTH = 12
        private const val TAG_BITS = 128
    }
}
