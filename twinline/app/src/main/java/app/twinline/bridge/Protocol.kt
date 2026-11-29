package app.twinline.bridge

import java.util.UUID

/** Constants shared with the iPhone app. See README.md for the full wire protocol. */
object Protocol {
    const val VERSION = 1

    val SERVICE_UUID: UUID = UUID.fromString("7c1e0a10-5b7d-4f3a-9a52-3d6b8f2e1c01")

    /** iPhone -> Android (write / write without response). */
    val RX_UUID: UUID = UUID.fromString("7c1e0a11-5b7d-4f3a-9a52-3d6b8f2e1c01")

    /** Android -> iPhone (notify). */
    val TX_UUID: UUID = UUID.fromString("7c1e0a12-5b7d-4f3a-9a52-3d6b8f2e1c01")

    val CCCD_UUID: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")

    const val FRAME_HELLO: Byte = 0x01
    const val FRAME_DATA: Byte = 0x02
    const val FRAME_AUDIO: Byte = 0x03

    const val SALT_LEN = 16
    const val MAX_FRAME = 256 * 1024
    const val HKDF_INFO = "twinline-session-v1"
}
