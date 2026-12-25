package io.github.kevin_the_llm.kevincalendar

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.GeneralSecurityException
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Seals bytes with AES-256-GCM. The key is made in Android's key store and
 * can't leave the phone, so a copy of the sealed files is of no use elsewhere.
 */
class Sealer(private val keyName: String) {
    /** Returns the random IV, then the sealed bytes. */
    fun seal(plain: ByteArray): ByteArray {
        val cipher = Cipher.getInstance(AES_GCM)
        cipher.init(Cipher.ENCRYPT_MODE, key())
        return cipher.iv + cipher.doFinal(plain)
    }

    /** Throws GeneralSecurityException when the bytes were changed or the key is gone. */
    fun open(sealed: ByteArray): ByteArray {
        if (sealed.size < IV_LENGTH) throw GeneralSecurityException("The file was cut short")
        val cipher = Cipher.getInstance(AES_GCM)
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(TAG_BITS, sealed, 0, IV_LENGTH))
        return cipher.doFinal(sealed, IV_LENGTH, sealed.size - IV_LENGTH)
    }

    /** After this nothing that was sealed can be opened again. */
    fun deleteKey() {
        openKeyStore().deleteEntry(keyName)
    }

    /** The key, made the first time it is needed. */
    private fun key(): SecretKey = synchronized(KEY_LOCK) {
        val savedKey = openKeyStore().getKey(keyName, null)
        if (savedKey is SecretKey) savedKey else makeKey()
    }

    private fun openKeyStore(): KeyStore {
        val store = KeyStore.getInstance(KEY_STORE)
        store.load(null)
        return store
    }

    private fun makeKey(): SecretKey {
        val purposes = KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        val description = KeyGenParameterSpec.Builder(keyName, purposes)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEY_STORE)
        generator.init(description)
        return generator.generateKey()
    }

    companion object {
        /** Two threads that both make the key would each replace the other's. */
        private val KEY_LOCK = Any()
        private const val KEY_STORE = "AndroidKeyStore"
        private const val AES_GCM = "AES/GCM/NoPadding"
        private const val IV_LENGTH = 12
        private const val TAG_BITS = 128
    }
}
