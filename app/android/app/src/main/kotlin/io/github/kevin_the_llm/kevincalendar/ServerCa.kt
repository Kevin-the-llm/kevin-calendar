package io.github.kevin_the_llm.kevincalendar

import android.content.Context
import android.content.SharedPreferences
import java.security.KeyStore
import java.security.cert.X509Certificate
import java.util.Base64

/**
 * The CA certificates the person installed on the phone, for a home server
 * with its own CA. Off until the person turns it on at sign-in. Dart then
 * trusts these and nothing else (lib/data/home_http_io.dart).
 */
object ServerCa {
    private const val PREFERENCES = "server_ca"
    private const val USES_PHONE_CAS = "uses_phone_cas"

    /** Android lists the certificates a person installed with this prefix. */
    private const val INSTALLED_BY_PERSON = "user:"

    private const val PEM_LINE_LENGTH = 64

    fun setUsesPhoneCas(context: Context, on: Boolean) {
        preferences(context).edit().putBoolean(USES_PHONE_CAS, on).commit()
    }

    /** For Dart: the switch and, while it is on, the phone's CAs. */
    fun describe(context: Context): Map<String, Any?> {
        val usesPhoneCas = preferences(context).getBoolean(USES_PHONE_CAS, false)
        val certificates = if (usesPhoneCas) installedCas() else emptyList()
        return mapOf(
            "usesPhoneCas" to usesPhoneCas,
            "pems" to certificates.map { toPem(it) },
            "names" to certificates.map { it.subjectX500Principal.name },
        )
    }

    private fun preferences(context: Context): SharedPreferences =
        context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)

    private fun installedCas(): List<X509Certificate> {
        val store = KeyStore.getInstance("AndroidCAStore")
        store.load(null)
        val certificates = mutableListOf<X509Certificate>()
        for (alias in store.aliases()) {
            if (!alias.startsWith(INSTALLED_BY_PERSON)) continue
            val certificate = store.getCertificate(alias)
            if (certificate is X509Certificate) certificates.add(certificate)
        }
        return certificates
    }

    /** The certificate as PEM text, which Dart's SecurityContext reads. */
    private fun toPem(certificate: X509Certificate): String {
        val body = Base64.getEncoder().encodeToString(certificate.encoded)
        val lines = body.chunked(PEM_LINE_LENGTH).joinToString("\n")
        return "-----BEGIN CERTIFICATE-----\n$lines\n-----END CERTIFICATE-----\n"
    }
}
