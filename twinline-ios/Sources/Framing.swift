import Foundation

/// Frame layout: length (4 bytes, big endian, counts type + body) | type (1 byte) | body.
enum Framing {
    static func encode(type: UInt8, body: Data) -> Data {
        var out = Data()
        var length = UInt32(1 + body.count).bigEndian
        withUnsafeBytes(of: &length) { out.append(contentsOf: $0) }
        out.append(type)
        out.append(body)
        return out
    }
}

/// Reassembles frames from the byte stream that BLE delivers in MTU-sized pieces.
final class FrameReader {
    var onFrame: ((UInt8, Data) -> Void)?
    var onError: (() -> Void)?

    private var buffer = Data()

    func reset() {
        buffer = Data()
    }

    func feed(_ chunk: Data) {
        buffer.append(chunk)
        while buffer.count >= 4 {
            let head = [UInt8](buffer.prefix(4))
            let length = head.reduce(0) { ($0 << 8) | Int($1) }
            if length < 1 || length > Wire.maxFrame {
                buffer = Data()
                onError?()
                return
            }
            if buffer.count < 4 + length { return }
            let type = buffer[buffer.startIndex + 4]
            let body = Data(buffer[(buffer.startIndex + 5)..<(buffer.startIndex + 4 + length)])
            buffer = Data(buffer.dropFirst(4 + length))
            onFrame?(type, body)
        }
    }
}
