import Foundation
import CoreBluetooth
import UIKit

enum LinkState: Equatable {
    case idle
    case bluetoothOff
    case unauthorized
    case scanning
    case connecting
    case linked
}

/// BLE central that finds the paired Android phone, runs the handshake and exchanges
/// encrypted JSON messages. Everything runs on the main queue, so no locking is needed.
///
/// Why scanning instead of reconnecting to a saved device: Android rotates its random
/// BLE address, so a saved identifier goes stale. We scan for the service UUID, connect,
/// and let the pairing-secret handshake decide whether it is really our phone.
final class BLEClient: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    var onState: ((LinkState) -> Void)?
    var onLinked: ((String?) -> Void)?
    var onUnlinked: (() -> Void)?
    var onMessage: (([String: Any]) -> Void)?
    var onAudio: ((Data) -> Void)?

    private(set) var isLinked = false

    private static let restoreID = "app.twinline.central"

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var rx: CBCharacteristic?
    private var tx: CBCharacteristic?
    private var psk: Data?
    private var session: CryptoSession?
    private var wanted = false
    private var ignored: [UUID: Date] = [:]
    private var watchdog: DispatchWorkItem?
    private var writeQueue: [Data] = []
    private let reader = FrameReader()

    override init() {
        super.init()
        reader.onFrame = { [weak self] type, body in self?.handleFrame(type, body) }
        reader.onError = { [weak self] in self?.failCurrent() }
    }

    // MARK: Public API

    func start(pairing: Pairing) {
        psk = pairing.psk
        wanted = true
        if let central {
            if central.state == .poweredOn { connectOrScan() }
        } else {
            central = CBCentralManager(
                delegate: self,
                queue: .main,
                options: [CBCentralManagerOptionRestoreIdentifierKey: Self.restoreID]
            )
        }
    }

    func stop() {
        wanted = false
        watchdog?.cancel()
        watchdog = nil
        central?.stopScan()
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        peripheral = nil
        resetLink()
        psk = nil
        onState?(.idle)
    }

    /// Sends one encrypted JSON message. Dropped if the link is not up.
    func send(_ object: [String: Any]) {
        guard isLinked else { return }
        sendRaw(object)
    }

    // MARK: Scanning and connecting

    private func connectOrScan() {
        guard wanted, let central, central.state == .poweredOn, peripheral == nil else { return }
        onState?(.scanning)
        central.scanForPeripherals(
            withServices: [Wire.serviceUUID],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
    }

    private func scheduleRescan(after delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.connectOrScan()
        }
    }

    private func armWatchdog(_ seconds: TimeInterval) {
        watchdog?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.failCurrent() }
        watchdog = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func resetLink() {
        session = nil
        isLinked = false
        rx = nil
        tx = nil
        writeQueue.removeAll()
        reader.reset()
    }

    /// Gives up on the current device (handshake failed, timed out, or bad data) and starts over.
    private func failCurrent() {
        watchdog?.cancel()
        watchdog = nil
        guard let p = peripheral else { return }
        let wasLinked = isLinked
        if !wasLinked {
            // Probably somebody else's phone advertising the same service. Skip it briefly.
            ignored[p.identifier] = Date().addingTimeInterval(10)
        }
        peripheral = nil
        resetLink()
        central?.cancelPeripheralConnection(p)
        if wasLinked { onUnlinked?() }
        scheduleRescan(after: 2)
    }

    // MARK: CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        switch c.state {
        case .poweredOn:
            connectOrScan()
        case .poweredOff:
            let wasLinked = isLinked
            peripheral = nil
            resetLink()
            if wasLinked { onUnlinked?() }
            onState?(.bluetoothOff)
        case .unauthorized:
            onState?(.unauthorized)
        default:
            break
        }
    }

    func centralManager(_ c: CBCentralManager, willRestoreState dict: [String: Any]) {
        // The old session keys are gone after a relaunch, so drop any surviving connection
        // and reconnect from scratch.
        if let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] {
            for p in restored { c.cancelPeripheralConnection(p) }
        }
    }

    func centralManager(
        _ c: CBCentralManager,
        didDiscover p: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        guard wanted, peripheral == nil else { return }
        if let until = ignored[p.identifier], until > Date() { return }
        c.stopScan()
        peripheral = p
        p.delegate = self
        onState?(.connecting)
        armWatchdog(30)
        c.connect(p, options: nil)
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        guard p.identifier == peripheral?.identifier else { return }
        p.discoverServices([Wire.serviceUUID])
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        guard p.identifier == peripheral?.identifier else { return }
        failCurrent()
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard p.identifier == peripheral?.identifier else { return }
        watchdog?.cancel()
        watchdog = nil
        let wasLinked = isLinked
        if !wasLinked { ignored[p.identifier] = Date().addingTimeInterval(10) }
        peripheral = nil
        resetLink()
        if wasLinked { onUnlinked?() }
        scheduleRescan(after: 1)
    }

    // MARK: CBPeripheralDelegate

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil,
              let service = p.services?.first(where: { $0.uuid == Wire.serviceUUID })
        else { return failCurrent() }
        p.discoverCharacteristics([Wire.rxUUID, Wire.txUUID], for: service)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil else { return failCurrent() }
        rx = service.characteristics?.first(where: { $0.uuid == Wire.rxUUID })
        tx = service.characteristics?.first(where: { $0.uuid == Wire.txUUID })
        guard rx != nil, let tx else { return failCurrent() }
        // Android sends its HELLO frame as soon as we subscribe.
        p.setNotifyValue(true, for: tx)
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if error != nil { failCurrent() }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil,
              characteristic.uuid == Wire.txUUID,
              let data = characteristic.value
        else { return }
        reader.feed(data)
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        pumpWrites()
    }

    // MARK: Protocol

    private func handleFrame(_ type: UInt8, _ body: Data) {
        switch type {
        case Wire.frameHello:
            guard session == nil, body.count == Wire.saltLen, let psk else { return failCurrent() }
            let saltPhone = Crypto.randomBytes(Wire.saltLen)
            session = CryptoSession.derive(psk: psk, saltPhone: saltPhone, saltAndroid: body)
            // Our salt first, then the first encrypted message that proves we know the secret.
            write(Framing.encode(type: Wire.frameHello, body: saltPhone))
            sendRaw([
                "t": "hello",
                "v": Wire.version,
                "name": UIDevice.current.name,
            ])

        case Wire.frameData:
            guard let session, let plain = session.open(body) else { return failCurrent() }
            guard let object = (try? JSONSerialization.jsonObject(with: plain)) as? [String: Any] else {
                return failCurrent()
            }
            if !isLinked {
                guard object["t"] as? String == "ready" else { return failCurrent() }
                isLinked = true
                watchdog?.cancel()
                watchdog = nil
                onState?(.linked)
                onLinked?(object["device"] as? String)
            } else {
                onMessage?(object)
            }

        case Wire.frameAudio:
            guard isLinked, let session, let plain = session.open(body) else { return failCurrent() }
            onAudio?(plain)

        default:
            failCurrent()
        }
    }

    /// Call audio. Dropped when the radio is behind, so the delay never grows.
    func sendAudio(_ data: Data) {
        guard isLinked, writeQueue.count < 40, let session, let sealed = session.seal(data) else { return }
        write(Framing.encode(type: Wire.frameAudio, body: sealed))
    }

    private func sendRaw(_ object: [String: Any]) {
        guard let session,
              JSONSerialization.isValidJSONObject(object),
              let plain = try? JSONSerialization.data(withJSONObject: object),
              let sealed = session.seal(plain)
        else { return }
        write(Framing.encode(type: Wire.frameData, body: sealed))
    }

    // MARK: Outgoing chunks

    private func write(_ frame: Data) {
        guard let p = peripheral, rx != nil else { return }
        // Stay within one ATT packet. Writes go without response (flow controlled by
        // peripheralIsReady), because one acknowledged write per radio event is too slow for audio.
        let chunk = max(20, p.maximumWriteValueLength(for: .withoutResponse))
        var offset = 0
        while offset < frame.count {
            let end = min(offset + chunk, frame.count)
            writeQueue.append(frame.subdata(in: offset..<end))
            offset = end
        }
        pumpWrites()
    }

    private func pumpWrites() {
        guard let p = peripheral, let rx else { return }
        while !writeQueue.isEmpty, p.canSendWriteWithoutResponse {
            p.writeValue(writeQueue.removeFirst(), for: rx, type: .withoutResponse)
        }
    }
}
