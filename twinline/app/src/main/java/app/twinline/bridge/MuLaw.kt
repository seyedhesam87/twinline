package app.twinline.bridge

/** G.711 mu-law, the codec used for call audio over Bluetooth (8 kHz, mono, 8 bits per sample). */
object MuLaw {
    private const val BIAS = 0x84
    private const val CLIP = 32635

    fun encode(sample: Int): Byte {
        var s = sample
        val sign = if (s < 0) {
            s = -s
            0x80
        } else 0
        if (s > CLIP) s = CLIP
        s += BIAS
        var exp = 7
        var mask = 0x4000
        while (exp > 0 && (s and mask) == 0) {
            exp--
            mask = mask shr 1
        }
        val mant = (s shr (exp + 3)) and 0x0F
        return (sign or (exp shl 4) or mant).inv().toByte()
    }

    fun decode(b: Byte): Short {
        val u = b.toInt().inv() and 0xFF
        val exp = (u shr 4) and 7
        val mant = u and 0x0F
        val s = (((mant shl 3) + BIAS) shl exp) - BIAS
        return (if (u and 0x80 != 0) -s else s).toShort()
    }
}
