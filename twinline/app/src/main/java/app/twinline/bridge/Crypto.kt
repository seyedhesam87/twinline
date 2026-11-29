package app.twinline.bridge

import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

object Crypto {
    private val rng = SecureRandom()

    fun randomBytes(n: Int): ByteArray = ByteArray(n).also { rng.nextBytes(it) }

    private fun hmac(key: ByteArray, data: ByteArray): ByteArray {
        val mac = Mac.getInstance("HmacSHA256")
        mac.init(SecretKeySpec(key, "HmacSHA256"))
        return mac.doFinal(data)
    }

    /** RFC 5869 HKDF with SHA-256. */
    fun hkdfSha256(ikm: ByteArray, salt: ByteArray, info: ByteArray, length: Int): ByteArray {
        val prk = hmac(salt, ikm)
        val out = ByteArrayOutputStream()
        var t = ByteArray(0)
        var counter = 1
        while (out.size() < length) {
            t = hmac(prk, t + info + byteArrayOf(counter.toByte()))
            out.write(t)
            counter++
        }
        return out.toByteArray().copyOf(length)
    }

    private fun nonce(counter: ByteArray): ByteArray = ByteArray(4) + counter

    /** Encrypts one direction. Output: counter(8, big endian) | ciphertext | tag(16). */
    class Sealer(key: ByteArray) {
        private val spec = SecretKeySpec(key, "AES")
        private var counter = 0L

        fun seal(plain: ByteArray): ByteArray {
            val ctr = ByteBuffer.allocate(8).putLong(counter++).array()
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, spec, GCMParameterSpec(128, nonce(ctr)))
            cipher.updateAAD(ctr)
            return ctr + cipher.doFinal(plain)
        }
    }

    /** Decrypts the other direction. Rejects tampering and replayed or reordered counters. */
    class Opener(key: ByteArray) {
        private val spec = SecretKeySpec(key, "AES")
        private var last = -1L

        fun open(body: ByteArray): ByteArray? {
            if (body.size < 8 + 16) return null
            val ctr = body.copyOfRange(0, 8)
            val value = ByteBuffer.wrap(ctr).long
            if (value <= last) return null
            return try {
                val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                cipher.init(Cipher.DECRYPT_MODE, spec, GCMParameterSpec(128, nonce(ctr)))
                cipher.updateAAD(ctr)
                val plain = cipher.doFinal(body, 8, body.size - 8)
                last = value
                plain
            } catch (e: Exception) {
                null
            }
        }
    }

    class Session(val sealer: Sealer, val opener: Opener)

    /**
     * New keys for every connection: both sides contribute a random salt, and each
     * direction gets its own key.
     */
    fun deriveSession(psk: ByteArray, saltPhone: ByteArray, saltAndroid: ByteArray): Session {
        val okm = hkdfSha256(
            ikm = psk,
            salt = saltPhone + saltAndroid,
            info = Protocol.HKDF_INFO.toByteArray(Charsets.UTF_8),
            length = 64,
        )
        val phoneToAndroid = okm.copyOfRange(0, 32)
        val androidToPhone = okm.copyOfRange(32, 64)
        return Session(sealer = Sealer(androidToPhone), opener = Opener(phoneToAndroid))
    }
}
