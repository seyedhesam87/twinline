package app.twinline.bridge

import java.nio.ByteBuffer

/** Frame layout: length(4, big endian, counts type + body) | type(1) | body. */
object Framing {
    fun encode(type: Byte, body: ByteArray): ByteArray {
        val len = 1 + body.size
        return ByteBuffer.allocate(4 + len).putInt(len).put(type).put(body).array()
    }
}

/** Reassembles frames from the byte stream that BLE delivers in MTU-sized pieces. */
class FrameReader(
    private val onFrame: (type: Byte, body: ByteArray) -> Unit,
    private val onError: () -> Unit,
) {
    private var buf = ByteArray(0)

    fun feed(chunk: ByteArray) {
        buf += chunk
        while (buf.size >= 4) {
            val len = ByteBuffer.wrap(buf, 0, 4).int
            if (len < 1 || len > Protocol.MAX_FRAME) {
                buf = ByteArray(0)
                onError()
                return
            }
            if (buf.size < 4 + len) return
            val type = buf[4]
            val body = buf.copyOfRange(5, 4 + len)
            buf = buf.copyOfRange(4 + len, buf.size)
            onFrame(type, body)
        }
    }
}
