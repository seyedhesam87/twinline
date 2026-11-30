import Foundation
import AVFoundation

/// G.711 mu-law, the codec used for call audio over Bluetooth (8 kHz, mono, 8 bits per sample).
enum MuLaw {
    private static let bias = 0x84
    private static let clip = 32635

    static func encode(_ sample: Int) -> UInt8 {
        var s = sample
        var sign = 0
        if s < 0 {
            s = -s
            sign = 0x80
        }
        if s > clip { s = clip }
        s += bias
        var exp = 7
        var mask = 0x4000
        while exp > 0 && (s & mask) == 0 {
            exp -= 1
            mask >>= 1
        }
        let mant = (s >> (exp + 3)) & 0x0F
        return ~UInt8(truncatingIfNeeded: sign | (exp << 4) | mant)
    }

    static func decode(_ byte: UInt8) -> Int16 {
        let u = Int(~byte & 0xFF)
        let exp = (u >> 4) & 7
        let mant = u & 0x0F
        let s = (((mant << 3) + bias) << exp) - bias
        return Int16(truncatingIfNeeded: (u & 0x80) != 0 ? -s : s)
    }
}

/// Plays the other person's voice (from the Android phone) and sends the iPhone microphone back.
/// Runs while a call is active and CallKit has activated the audio session.
final class CallAudio {
    /// Called with 40 ms mu-law packets (320 bytes) from the microphone.
    var onMicPacket: ((Data) -> Void)?

    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode?
    private(set) var running = false

    // Playback ring buffer, touched from the render thread and the main thread.
    private let lock = NSLock()
    private var ring: [Float] = []
    private var primed = false
    private let maxBuffered = 8000 * 6 / 10      // 600 ms
    private let primeAt = 8000 / 10              // 100 ms

    // Microphone resampling state (tap thread only).
    private var micPos = 0.0
    private var micLast: Float = 0
    private var micPending: [Float] = []

    private(set) var packetsIn = 0
    private(set) var packetsOut = 0
    /// For the diagnostics line in Settings.
    private(set) var tapCalls = 0
    private(set) var restarts = 0
    private var configObserver: NSObjectProtocol?

    var debugText: String {
        let f = engine.inputNode.outputFormat(forBus: 0)
        return "engine \(engine.isRunning ? "running" : "STOPPED"), mic \(Int(f.sampleRate)) Hz/\(f.channelCount) ch, "
            + "mic callbacks \(tapCalls), restarts \(restarts)"
    }

    func start() throws {
        guard !running else { return }
        lock.lock(); ring.removeAll(); primed = false; lock.unlock()
        micPos = 0; micLast = 0; micPending.removeAll()
        packetsIn = 0; packetsOut = 0

        // Echo cancellation and noise suppression for the hands-free style conversation.
        try? engine.inputNode.setVoiceProcessingEnabled(true)

        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 8000, channels: 1, interleaved: false)!
        let node = AVAudioSourceNode(format: format) { [weak self] _, _, frames, buffers in
            guard let self else { return noErr }
            let list = UnsafeMutableAudioBufferListPointer(buffers)
            guard let out = list.first?.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            self.lock.lock()
            if !self.primed && self.ring.count >= self.primeAt { self.primed = true }
            let take = self.primed ? min(Int(frames), self.ring.count) : 0
            for i in 0..<take { out[i] = self.ring[i] }
            if take > 0 { self.ring.removeFirst(take) }
            if self.primed && take < Int(frames) { self.primed = false }
            self.lock.unlock()
            if take < Int(frames) {
                for i in take..<Int(frames) { out[i] = 0 }
            }
            return noErr
        }
        source = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)

        tapCalls = 0; restarts = 0
        installTap()

        engine.prepare()
        try engine.start()
        running = true

        // iOS stops the engine when the route or the voice processing settings change under
        // it. Put the microphone tap back and start again instead of staying silent.
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            guard let self, self.running else { return }
            self.restarts += 1
            self.engine.inputNode.removeTap(onBus: 0)
            self.installTap()
            self.engine.prepare()
            try? self.engine.start()
        }
    }

    private func installTap() {
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            self?.handleMic(buffer)
        }
    }

    func stop() {
        guard running else { return }
        running = false
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        if let source {
            engine.detach(source)
            self.source = nil
        }
        try? engine.inputNode.setVoiceProcessingEnabled(false)
        lock.lock(); ring.removeAll(); primed = false; lock.unlock()
    }

    /// A 40 ms mu-law packet from the Android phone.
    func play(_ data: Data) {
        guard running else { return }
        packetsIn += 1
        var floats = [Float]()
        floats.reserveCapacity(data.count)
        for byte in data { floats.append(Float(MuLaw.decode(byte)) / 32768) }
        lock.lock()
        ring.append(contentsOf: floats)
        if ring.count > maxBuffered { ring.removeFirst(ring.count - maxBuffered) }
        lock.unlock()
    }

    // MARK: Microphone

    private func handleMic(_ buffer: AVAudioPCMBuffer) {
        tapCalls += 1
        guard let channel = buffer.floatChannelData?[0] else { return }
        let count = Int(buffer.frameLength)
        let ratio = buffer.format.sampleRate / 8000
        guard count > 0, ratio >= 1 else { return }

        // Linear resampling to 8 kHz; the first channel is the processed microphone signal.
        var pos = micPos
        while pos < Double(count) {
            let i = Int(pos)
            let frac = Float(pos - Double(i))
            let a = i == 0 ? micLast : channel[i - 1]
            let b = channel[i]
            micPending.append(a + (b - a) * frac)
            pos += ratio
        }
        micPos = pos - Double(count)
        micLast = channel[count - 1]

        while micPending.count >= 320 {
            var packet = Data(count: 320)
            for i in 0..<320 {
                let v = Int(max(-1, min(1, micPending[i])) * 32767)
                packet[i] = MuLaw.encode(v)
            }
            micPending.removeFirst(320)
            packetsOut += 1
            let send = packet
            DispatchQueue.main.async { [weak self] in self?.onMicPacket?(send) }
        }
    }
}
