package app.twinline.bridge

import android.content.Context
import java.io.ByteArrayInputStream
import java.io.File
import java.math.BigInteger
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.PrivateKey
import java.security.SecureRandom
import java.security.Signature
import java.security.cert.Certificate
import java.security.cert.CertificateFactory
import java.security.spec.PKCS8EncodedKeySpec
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/** The key that identifies this app to the phone's own Wireless debugging. Created once. */
object AdbKeys {
    class Pair(val key: PrivateKey, val cert: Certificate)

    @Synchronized
    fun load(context: Context): Pair {
        val keyFile = File(context.filesDir, "adb_key.pk8")
        val certFile = File(context.filesDir, "adb_cert.der")
        if (keyFile.exists() && certFile.exists()) {
            try {
                val key = KeyFactory.getInstance("RSA").generatePrivate(PKCS8EncodedKeySpec(keyFile.readBytes()))
                val cert = CertificateFactory.getInstance("X.509").generateCertificate(ByteArrayInputStream(certFile.readBytes()))
                return Pair(key, cert)
            } catch (e: Exception) {
                // regenerate below
            }
        }
        val generator = KeyPairGenerator.getInstance("RSA")
        generator.initialize(2048, SecureRandom())
        val pair = generator.generateKeyPair()
        val der = selfSigned(pair.public.encoded, pair.private)
        keyFile.writeBytes(pair.private.encoded)
        certFile.writeBytes(der)
        val cert = CertificateFactory.getInstance("X.509").generateCertificate(ByteArrayInputStream(der))
        return Pair(pair.private, cert)
    }

    // ---- minimal DER writer: just enough for one self-signed certificate ------------------------

    private fun len(n: Int): ByteArray = when {
        n < 128 -> byteArrayOf(n.toByte())
        n < 256 -> byteArrayOf(0x81.toByte(), n.toByte())
        else -> byteArrayOf(0x82.toByte(), (n shr 8).toByte(), n.toByte())
    }

    private fun tlv(tag: Int, vararg parts: ByteArray): ByteArray {
        var body = ByteArray(0)
        for (p in parts) body += p
        return byteArrayOf(tag.toByte()) + len(body.size) + body
    }

    private fun seq(vararg p: ByteArray) = tlv(0x30, *p)
    private fun set(vararg p: ByteArray) = tlv(0x31, *p)
    private fun integer(v: BigInteger) = tlv(0x02, v.toByteArray())
    private fun nul() = byteArrayOf(0x05, 0x00)

    private fun oid(dotted: String): ByteArray {
        val arcs = dotted.split('.').map { it.toLong() }
        val out = ArrayList<Byte>()
        out.add((arcs[0] * 40 + arcs[1]).toByte())
        for (arc in arcs.drop(2)) {
            val chunks = ArrayList<Int>()
            var v = arc
            do {
                chunks.add((v and 0x7F).toInt())
                v = v shr 7
            } while (v > 0)
            for (i in chunks.indices.reversed()) {
                out.add((chunks[i] or if (i == 0) 0 else 0x80).toByte())
            }
        }
        return tlv(0x06, out.toByteArray())
    }

    private fun utcTime(date: Date): ByteArray {
        val f = SimpleDateFormat("yyMMddHHmmss'Z'", Locale.US)
        f.timeZone = TimeZone.getTimeZone("UTC")
        return tlv(0x17, f.format(date).toByteArray(Charsets.US_ASCII))
    }

    private fun selfSigned(publicKeyInfo: ByteArray, privateKey: PrivateKey): ByteArray {
        val sigAlg = seq(oid("1.2.840.113549.1.1.11"), nul()) // sha256WithRSAEncryption
        val name = seq(set(seq(oid("2.5.4.3"), tlv(0x0C, "TwinLine".toByteArray()))))
        val now = System.currentTimeMillis()
        val validity = seq(utcTime(Date(now - 86_400_000L)), utcTime(Date(now + 20L * 365 * 86_400_000L)))
        val tbs = seq(
            byteArrayOf(0xA0.toByte(), 0x03, 0x02, 0x01, 0x02), // version 3
            integer(BigInteger(64, SecureRandom()).abs().add(BigInteger.ONE)),
            sigAlg,
            name,
            validity,
            name,
            publicKeyInfo,
        )
        val signer = Signature.getInstance("SHA256withRSA")
        signer.initSign(privateKey)
        signer.update(tbs)
        val signature = signer.sign()
        return seq(tbs, sigAlg, tlv(0x03, byteArrayOf(0x00), signature))
    }
}
