import Foundation
import CallKit
import AVFoundation

/// Shows calls from the Android phone on the iPhone's own call screen and turns the
/// user's taps (answer, end, dial) into requests for the Android phone.
///
/// The call audio itself stays on the Android phone: iOS does not let apps act as a
/// Bluetooth headset, and Android does not let apps capture call audio.
final class CallManager: NSObject, CXProviderDelegate {
    private enum Phase {
        case none
        case incoming
        case outgoing
        case active
    }

    var onAnswer: (() -> Void)?
    var onEnd: (() -> Void)?
    var onDial: ((String) -> Void)?
    var onFailure: ((String) -> Void)?
    /// Reports what CallKit answered, for the diagnostics screen.
    var onReport: ((String) -> Void)?
    /// The system turned the call audio session on or off.
    var onAudioSession: ((Bool) -> Void)?

    private let provider: CXProvider
    private let controller = CXCallController()
    private var callID: UUID?
    private var phase: Phase = .none

    override init() {
        let config = CXProviderConfiguration()
        config.supportsVideo = false
        config.maximumCallGroups = 1
        config.maximumCallsPerCallGroup = 1
        config.supportedHandleTypes = [.phoneNumber, .generic]
        provider = CXProvider(configuration: config)
        super.init()
        provider.setDelegate(self, queue: .main)
    }

    // MARK: From the Android phone

    func reportIncoming(number: String?, name: String?) {
        let update = CXCallUpdate()
        if let number, !number.isEmpty {
            update.remoteHandle = CXHandle(type: .phoneNumber, value: number)
        } else {
            update.remoteHandle = CXHandle(type: .generic, value: "Unknown")
        }
        update.localizedCallerName = name ?? number
        update.hasVideo = false
        update.supportsHolding = false
        update.supportsGrouping = false
        update.supportsUngrouping = false
        update.supportsDTMF = false

        // Android often reports the ringing state twice, the second time with the number.
        if let callID, phase == .incoming {
            provider.reportCall(with: callID, updated: update)
            return
        }
        guard callID == nil else { return }

        let id = UUID()
        callID = id
        phase = .incoming
        provider.reportNewIncomingCall(with: id, update: update) { [weak self] error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let error {
                    let ns = error as NSError
                    self.onReport?("incoming failed: \(ns.domain) \(ns.code)")
                    self.onFailure?(String(localized: "The iPhone refused to show the incoming call.") + " (\(ns.code))")
                    self.clear()
                } else {
                    self.onReport?("incoming shown")
                }
            }
        }
    }

    /// The Android phone says the call is now active.
    func reportActive() {
        guard let callID else { return }
        switch phase {
        case .incoming:
            // Answered on the Android phone itself.
            provider.reportCall(with: callID, endedAt: Date(), reason: .answeredElsewhere)
            clear()
        case .outgoing:
            provider.reportOutgoingCall(with: callID, connectedAt: Date())
            phase = .active
        case .active, .none:
            break
        }
    }

    /// The call is over (hung up, missed, or the link dropped).
    func reportEnded() {
        guard let callID else { return }
        let reason: CXCallEndedReason = (phase == .incoming) ? .unanswered : .remoteEnded
        provider.reportCall(with: callID, endedAt: Date(), reason: reason)
        clear()
    }

    func reportFailed() {
        guard let callID else { return }
        provider.reportCall(with: callID, endedAt: Date(), reason: .failed)
        clear()
    }

    // MARK: From the iPhone user

    func startOutgoing(number: String) {
        guard callID == nil else { return }
        let action = CXStartCallAction(call: UUID(), handle: CXHandle(type: .phoneNumber, value: number))
        action.isVideo = false
        controller.request(CXTransaction(action: action)) { [weak self] error in
            DispatchQueue.main.async {
                guard let error else {
                    self?.onReport?("outgoing accepted")
                    return
                }
                let ns = error as NSError
                self?.onReport?("outgoing failed: \(ns.domain) \(ns.code)")
                self?.onFailure?(String(localized: "The call could not be started.") + " (\(ns.code))")
            }
        }
    }

    /// The user ended the call from the app's own call screen.
    func requestEnd() {
        guard let callID else {
            onEnd?()
            return
        }
        controller.request(CXTransaction(action: CXEndCallAction(call: callID))) { [weak self] error in
            if error != nil { DispatchQueue.main.async { self?.onEnd?(); self?.clear() } }
        }
    }

    /// The user answered from the app's own call screen.
    func requestAnswer() {
        guard let callID, phase == .incoming else { return }
        controller.request(CXTransaction(action: CXAnswerCallAction(call: callID))) { [weak self] error in
            if error != nil { DispatchQueue.main.async { self?.onAnswer?() } }
        }
    }

    private func clear() {
        callID = nil
        phase = .none
    }

    // MARK: CXProviderDelegate

    func providerDidReset(_ provider: CXProvider) {
        clear()
    }

    private func prepareAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth])
    }

    func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        onAudioSession?(true)
    }

    func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        onAudioSession?(false)
    }

    func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        prepareAudioSession()
        callID = action.callUUID
        phase = .outgoing
        provider.reportOutgoingCall(with: action.callUUID, startedConnectingAt: Date())
        onDial?(action.handle.value)
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        prepareAudioSession()
        phase = .active
        onAnswer?()
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        onEnd?()
        clear()
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXSetHeldCallAction) {
        action.fulfill()
    }
}
