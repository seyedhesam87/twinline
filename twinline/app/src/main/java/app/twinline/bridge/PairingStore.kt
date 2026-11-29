package app.twinline.bridge

import android.content.Context
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONObject
import java.security.KeyStore
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Wraps the pairing secret with a key that never leaves the Android Keystore. */
private object KeystoreBox {
    private const val ALIAS = "twinline_psk_wrap"

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        gen.init(
            KeyGenParameterSpec.Builder(
                ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return gen.generateKey()
    }

    fun seal(plain: ByteArray): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val ct = cipher.doFinal(plain)
        return Base64.encodeToString(cipher.iv + ct, Base64.NO_WRAP)
    }

    fun open(stored: String): ByteArray? = try {
        val raw = Base64.decode(stored, Base64.NO_WRAP)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, raw, 0, 12))
        cipher.doFinal(raw, 12, raw.size - 12)
    } catch (e: Exception) {
        null
    }
}

class PairingStore(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences("pairing", Context.MODE_PRIVATE)

    fun isPaired(): Boolean = prefs.contains(KEY_PSK) && psk() != null

    /** True once an iPhone has completed the encrypted handshake with this secret. */
    fun isConfirmed(): Boolean = prefs.getBoolean(KEY_CONFIRMED, false)

    fun markConfirmed() {
        prefs.edit().putBoolean(KEY_CONFIRMED, true).apply()
    }

    fun createPairing() {
        val psk = Crypto.randomBytes(32)
        prefs.edit()
            .putString(KEY_PSK, KeystoreBox.seal(psk))
            .putString(KEY_ID, UUID.randomUUID().toString())
            .putBoolean(KEY_CONFIRMED, false)
            .apply()
    }

    fun psk(): ByteArray? = prefs.getString(KEY_PSK, null)?.let { KeystoreBox.open(it) }

    fun clear() {
        prefs.edit().clear().apply()
    }

    /** Content of the pairing QR code. Contains the secret, so it is only shown until the first link. */
    fun qrPayload(): String? {
        val psk = psk() ?: return null
        val id = prefs.getString(KEY_ID, null) ?: return null
        return JSONObject()
            .put("v", Protocol.VERSION)
            .put("id", id)
            .put("key", Base64.encodeToString(psk, Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING))
            .put("svc", Protocol.SERVICE_UUID.toString())
            .put("name", Build.MODEL)
            .toString()
    }

    private companion object {
        const val KEY_PSK = "psk"
        const val KEY_ID = "id"
        const val KEY_CONFIRMED = "confirmed"
    }
}
