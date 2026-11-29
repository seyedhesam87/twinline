import Foundation
import CryptoKit

enum Crypto {
    static func randomBytes(_ n: Int) -> Data {
        Data((0..<n).map { _ in UInt8.random(in: 0...255) })
    }
}

/// Per-connection encryption state. Mirrors Crypto.kt on the Android side.
///
/// Message format: counter (8 bytes, big endian) | ciphertext | tag (16 bytes)
/// Nonce: 4 zero bytes + counter. AAD: the 8 counter bytes.
final class CryptoSession {
    private let sendKey: SymmetricKey
    private let recvKey: SymmetricKey
    private var sendCounter: UInt64 = 0
    private var lastRecv: UInt64?

    private init(sendKey: SymmetricKey, recvKey: SymmetricKey) {
        self.sendKey = sendKey
        self.recvKey = recvKey
    }

    /// HKDF-SHA256 over the pairing secret. Bytes 0..31 protect iPhone -> Android,
    /// bytes 32..63 protect Android -> iPhone.
    static func derive(psk: Data, saltPhone: Data, saltAndroid: Data) -> CryptoSession {
        let okm = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: psk),
            salt: saltPhone + saltAndroid,
            info: Data(Wire.hkdfInfo.utf8),
            outputByteCount: 64
        )
        let bytes = okm.withUnsafeBytes { Data($0) }
        return CryptoSession(
            sendKey: SymmetricKey(data: bytes.prefix(32)),
            recvKey: SymmetricKey(data: bytes.suffix(32))
        )
    }

    private static func counterBytes(_ value: UInt64) -> Data {
        var be = value.bigEndian
        return withUnsafeBytes(of: &be) { Data($0) }
    }

    private static func nonce(for counter: Data) throws -> AES.GCM.Nonce {
        try AES.GCM.Nonce(data: Data(repeating: 0, count: 4) + counter)
    }

    func seal(_ plain: Data) -> Data? {
        let counter = Self.counterBytes(sendCounter)
        sendCounter += 1
        do {
            let box = try AES.GCM.seal(
                plain,
                using: sendKey,
                nonce: Self.nonce(for: counter),
                authenticating: counter
            )
            return counter + box.ciphertext + box.tag
        } catch {
            return nil
        }
    }

    /// Returns nil on tampering, replay or reordering.
    func open(_ body: Data) -> Data? {
        guard body.count >= 8 + 16 else { return nil }
        let counter = Data(body.prefix(8))
        let value = counter.reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        if let last = lastRecv, value <= last { return nil }

        let rest = Data(body.dropFirst(8))
        let ciphertext = Data(rest.dropLast(16))
        let tag = Data(rest.suffix(16))
        do {
            let box = try AES.GCM.SealedBox(
                nonce: Self.nonce(for: counter),
                ciphertext: ciphertext,
                tag: tag
            )
            let plain = try AES.GCM.open(box, using: recvKey, authenticating: counter)
            lastRecv = value
            return plain
        } catch {
            return nil
        }
    }
}
