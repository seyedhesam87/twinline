import Foundation
import CoreBluetooth

/// Constants shared with the Android app. See README.md for the full wire protocol.
enum Wire {
    static let version = 1

    static let serviceUUID = CBUUID(string: "7c1e0a10-5b7d-4f3a-9a52-3d6b8f2e1c01")

    /// iPhone -> Android (we write here).
    static let rxUUID = CBUUID(string: "7c1e0a11-5b7d-4f3a-9a52-3d6b8f2e1c01")

    /// Android -> iPhone (we subscribe to notifications here).
    static let txUUID = CBUUID(string: "7c1e0a12-5b7d-4f3a-9a52-3d6b8f2e1c01")

    static let frameHello: UInt8 = 0x01
    static let frameData: UInt8 = 0x02
    static let frameAudio: UInt8 = 0x03

    static let saltLen = 16
    static let maxFrame = 256 * 1024
    static let hkdfInfo = "twinline-session-v1"
}
