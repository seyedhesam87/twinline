import Foundation
import Observation
import UIKit
import ActivityKit
import AVFoundation

struct CallInfo: Equatable {
    var title: String
    /// "dialing", "ringing" or "active"
    var state: String
    var since: Date?
}

private struct ActiveCall {
    var number: String?
    var name: String?
    var incoming: Bool
    var answered: Bool
    var ts: Int64
    var connectedAt: Date?
}

private struct LastCode {
    var code: String
    var from: String
    var at: Date
}

/// Single source of truth for the UI. Everything here runs on the main thread:
/// Bluetooth and CallKit are both created with the main queue.
@Observable
final class AppModel {
    static let shared = AppModel()

    // MARK: Persisted data

    var messages: [Sms] = []
    var contacts: [Contact] = []
    var sims: [Sim] = []
    var calls: [CallRecord] = []

    // MARK: Live state

    var pairing: Pairing?
    var link: LinkState = .idle
    var androidName: String?
    var defaultSim: Int = -1
    var liveActivityEnabled: Bool = true
    var failedMessageIDs: Set<String> = []
    var errorMessage: String?
    var battery: Int?
    var charging = false
    var simSignals: [TwinLineAttributes.SimSignal] = []
    var lastCallEvent = "-"
    var lastCallKitResult = "-"
    var callInfo: CallInfo? {
        didSet { if callInfo == nil { callMinimized = false } }
    }
    /// The call screen is tucked away so other tabs can be used during the call.
    var callMinimized = false
    var islandBattery = true
    var islandSignal = true
    var islandCarrier = true
    var islandDevice = true
    var islandCall = true
    var islandCode = true
    var callAudioEnabled = true
    var androidSpeaker = true
    var audioStatus = "-"
    var androidAudioInfo = "-"
    var audioStats = "-"
    var audioWhy = "-"

    // Conversation extras (kept on this iPhone only)
    var pinned: Set<String> = []
    var muted: Set<String> = []
    var unread: [String: Int] = [:]
    var favorites: Set<Int64> = []
    var templates: [String] = []
    var notifyMessages = true
    var notifyBattery = true
    var notifyAway = true
    var notifyMissed = true
    var openThreadKey: String?
    /// Set when a notification is tapped; the Messages tab opens this conversation.
    var pendingOpen: String?

    @ObservationIgnored private let ble = BLEClient()
    @ObservationIgnored private let callManager = CallManager()
    @ObservationIgnored private let notifier = Notifier()
    @ObservationIgnored private let liveActivity = LiveActivityManager()
    @ObservationIgnored private let callAudio = CallAudio()
    @ObservationIgnored private var audioSessionActive = false
    @ObservationIgnored private var audioOn = false
    @ObservationIgnored private var audioTimer: Timer?
    @ObservationIgnored private var audioFallback: DispatchWorkItem?
    @ObservationIgnored private var contactIndex: [String: String] = [:]
    @ObservationIgnored private var pendingContacts: [Contact] = []
    @ObservationIgnored private var saveWork: DispatchWorkItem?
    @ObservationIgnored private var activeCall: ActiveCall?
    @ObservationIgnored private var pendingDial: String?
    @ObservationIgnored private var dialRequestID: String?
    @ObservationIgnored private var sendRequests: [String: String] = [:]
    @ObservationIgnored private var lastCode: LastCode?
    @ObservationIgnored private var isForeground = false
    @ObservationIgnored private var awayWork: DispatchWorkItem?
    @ObservationIgnored private var batteryAlerted = false

    private init() {
        let snapshot = Persistence.load()
        messages = snapshot.sms
        contacts = snapshot.contacts
        sims = snapshot.sims
        calls = snapshot.calls
        defaultSim = UserDefaults.standard.object(forKey: "defaultSim") as? Int ?? -1
        liveActivityEnabled = UserDefaults.standard.object(forKey: "liveActivity") as? Bool ?? true
        for key in ["Battery", "Signal", "Carrier", "Device", "Call", "Code"] {
            let value = UserDefaults.standard.object(forKey: "island" + key) as? Bool ?? true
            setIsland(key, value, save: false)
        }
        callAudioEnabled = UserDefaults.standard.object(forKey: "callAudio") as? Bool ?? true
        androidSpeaker = UserDefaults.standard.object(forKey: "androidSpeaker") as? Bool ?? true
        pairing = PairingStore.load()
        rebuildContactIndex()
        loadExtras()
        notifier.setup()
        notifier.onReply = { [weak self] addr, text in self?.replyFromNotification(addr, text) }
        notifier.onRead = { [weak self] addr in self?.markRead(addr) }
        notifier.onCall = { [weak self] addr in self?.dial(addr) }
        notifier.onOpen = { [weak self] addr in self?.pendingOpen = addr }
        wireCalls()
        wireBLE()
        if let pairing { ble.start(pairing: pairing) }
    }

    // MARK: Wiring

    private func wireBLE() {
        ble.onState = { [weak self] state in
            guard let self else { return }
            let wasLinked = self.link == .linked
            self.link = state
            if wasLinked != (state == .linked) { self.refreshActivity() }
        }
        ble.onLinked = { [weak self] name in self?.handleLinked(name) }
        ble.onUnlinked = { [weak self] in self?.handleUnlinked() }
        ble.onMessage = { [weak self] message in self?.handle(message) }
        ble.onAudio = { [weak self] data in self?.callAudio.play(data) }
        callAudio.onMicPacket = { [weak self] data in self?.ble.sendAudio(data) }
    }

    private func wireCalls() {
        callManager.onAnswer = { [weak self] in self?.ble.send(["t": "answer"]) }
        callManager.onEnd = { [weak self] in self?.ble.send(["t": "hangup"]) }
        callManager.onDial = { [weak self] number in self?.sendDial(number) }
        callManager.onFailure = { [weak self] text in
            self?.errorMessage = text
            self?.callInfo = nil
        }
        callManager.onReport = { [weak self] text in self?.lastCallKitResult = text }
        callManager.onAudioSession = { [weak self] active in
            self?.audioSessionActive = active
            self?.updateAudio()
        }
    }

    // MARK: App lifecycle (called from the scene phase)

    func appBecameActive() {
        isForeground = true
        if callAudioEnabled { requestMicrophone() }
        refreshActivity()
        if link == .linked { syncSms() }
    }

    func appLeftForeground() {
        isForeground = false
    }

    // MARK: Pairing

    @discardableResult
    func pair(qr: String) -> Bool {
        guard let new = PairingQR.parse(qr) else { return false }
        ble.stop()
        PairingStore.save(new)
        pairing = new
        androidName = new.androidName
        notifier.requestPermission()
        ble.start(pairing: new)
        return true
    }

    func unpair() {
        ble.stop()
        PairingStore.clear()
        Persistence.clear()
        liveActivity.end()
        pairing = nil
        link = .idle
        androidName = nil
        messages = []
        contacts = []
        sims = []
        calls = []
        failedMessageIDs = []
        contactIndex = [:]
        activeCall = nil
        lastCode = nil
        pinned = []
        muted = []
        unread = [:]
        favorites = []
        saveExtras()
        notifier.setBadge(0)
        battery = nil
        charging = false
        simSignals = []
    }

    // MARK: Settings

    func setDefaultSim(_ sub: Int) {
        defaultSim = sub
        UserDefaults.standard.set(sub, forKey: "defaultSim")
    }

    func setLiveActivityEnabled(_ on: Bool) {
        liveActivityEnabled = on
        UserDefaults.standard.set(on, forKey: "liveActivity")
        refreshActivity()
    }

    func setIsland(_ key: String, _ on: Bool, save: Bool = true) {
        switch key {
        case "Battery": islandBattery = on
        case "Signal": islandSignal = on
        case "Carrier": islandCarrier = on
        case "Device": islandDevice = on
        case "Call": islandCall = on
        default: islandCode = on
        }
        if save {
            UserDefaults.standard.set(on, forKey: "island" + key)
            refreshActivity()
        }
    }

    func setCallAudioEnabled(_ on: Bool) {
        callAudioEnabled = on
        UserDefaults.standard.set(on, forKey: "callAudio")
        if on { requestMicrophone() }
        updateAudio()
    }

    func setAndroidSpeaker(_ on: Bool) {
        androidSpeaker = on
        UserDefaults.standard.set(on, forKey: "androidSpeaker")
    }

    private func requestMicrophone() {
        AVAudioApplication.requestRecordPermission { _ in }
    }

    /// Talking through the iPhone needs: the setting on, the call connected, and the call audio
    /// session turned on by CallKit.
    private func updateAudio() {
        let connected = activeCall.map { $0.answered || !$0.incoming } ?? false
        let micGranted = AVAudioApplication.shared.recordPermission == .granted
        audioWhy = "setting \(callAudioEnabled ? "on" : "off"), link \(link == .linked ? "ok" : "no"), "
            + "call \(connected ? "connected" : "not connected"), "
            + "iOS audio \(audioSessionActive ? "active" : "not active"), "
            + "microphone \(micGranted ? "allowed" : "NOT allowed")"

        // CallKit normally switches the audio on a moment after the call connects. If it stays
        // silent for 2 seconds, switch it on ourselves instead of staying mute.
        audioFallback?.cancel()
        if callAudioEnabled, link == .linked, connected, !audioSessionActive {
            let work = DispatchWorkItem { [weak self] in
                guard let self, !self.audioSessionActive else { return }
                try? AVAudioSession.sharedInstance().setActive(true)
                self.audioSessionActive = true
                self.updateAudio()
            }
            audioFallback = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
        }

        let want = callAudioEnabled && link == .linked && connected && audioSessionActive && micGranted
        guard want != audioOn else { return }
        audioOn = want
        if want {
            do {
                try callAudio.start()
                ble.send(["t": "audio", "on": true, "speaker": androidSpeaker])
                audioStatus = "talking"
                audioTimer?.invalidate()
                audioTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                    guard let self else { return }
                    self.audioStats = "heard \(self.callAudio.packetsIn) packets, sent \(self.callAudio.packetsOut). " + self.callAudio.debugText
                }
            } catch {
                audioOn = false
                audioStatus = "iPhone audio failed: \((error as NSError).domain) \((error as NSError).code)"
            }
        } else {
            audioTimer?.invalidate()
            ble.send(["t": "audio", "on": false])
            callAudio.stop()
            audioStatus = "stopped"
            audioStats = "heard \(callAudio.packetsIn) packets, sent \(callAudio.packetsOut)"
        }
    }

    var liveActivitiesAllowed: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    func syncAll() {
        ble.send(["t": "get_sims"])
        syncSms()
        ble.send(["t": "get_contacts"])
        ble.send(["t": "get_status"])
    }

    private func syncSms() {
        // Texts keep the Android receive time; live ones carry the network time, which can be
        // a bit earlier. Ask for a few minutes of overlap and let the de-duplication sort it out.
        let since = max(0, (messages.map(\.ts).max() ?? 0) - 300_000)
        ble.send(["t": "get_sms", "since": since, "limit": 500])
    }

    // MARK: Link events

    private func handleLinked(_ name: String?) {
        awayWork?.cancel()
        if let name { androidName = name }
        refreshActivity()
        syncAll()
    }

    private func handleUnlinked() {
        awayWork?.cancel()
        if notifyAway {
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.link != .linked else { return }
                self.notifier.notify(
                    title: String(localized: "Android phone is out of reach"),
                    body: String(localized: "Did you leave it behind?"),
                    urgent: true)
            }
            awayWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 90, execute: work)
        }
        callInfo = nil
        if activeCall != nil {
            activeCall = nil
            pendingDial = nil
            callManager.reportEnded()
        }
        refreshActivity()
        updateAudio()
    }

    // MARK: Messages from the Android phone

    private func handle(_ message: [String: Any]) {
        switch (message["t"] as? String) ?? "" {
        case "sms":
            if let sms = Sms(json: message) {
                addMessages([sms], live: (message["live"] as? Bool) ?? false)
            }
        case "sms_batch":
            let items = (message["items"] as? [[String: Any]]) ?? []
            addMessages(items.compactMap(Sms.init(json:)), live: false)
        case "contacts":
            handleContacts(message)
        case "sims":
            let items = (message["items"] as? [[String: Any]]) ?? []
            sims = items.compactMap(Sim.init(json:))
            if defaultSim != -1, !sims.contains(where: { $0.sub == defaultSim }) {
                setDefaultSim(-1)
            }
            scheduleSave()
        case "status":
            handleStatus(message)
        case "audio_state":
            androidAudioInfo = (message["info"] as? String) ?? ""
        case "call":
            handleCall(message)
        case "result":
            handleResult(message)
        default:
            break
        }
    }

    private func handleContacts(_ message: [String: Any]) {
        let seq = (message["seq"] as? Int) ?? 0
        let last = (message["last"] as? Bool) ?? false
        if seq == 0 { pendingContacts = [] }
        let items = (message["items"] as? [[String: Any]]) ?? []
        pendingContacts += items.compactMap(Contact.init(json:))
        guard last else { return }
        contacts = pendingContacts.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        pendingContacts = []
        rebuildContactIndex()
        scheduleSave()
    }

    private func addMessages(_ new: [Sms], live: Bool) {
        var added: [Sms] = []
        for sms in new where !isDuplicate(sms) {
            messages.append(sms)
            added.append(sms)
        }
        guard !added.isEmpty else { return }
        messages.sort { $0.ts < $1.ts }
        if messages.count > 5000 { messages.removeFirst(messages.count - 5000) }
        scheduleSave()

        guard live else { return }
        var alert: (title: String, body: String)?
        for sms in added where sms.incoming {
            let who = sms.name ?? name(for: sms.addr) ?? sms.addr
            let key = Self.key(for: sms.addr)
            let watching = isForeground && openThreadKey == key
            if !watching { unread[key, default: 0] += 1 }
            if notifyMessages, !muted.contains(key), !watching {
                notifier.notify(
                    title: who,
                    body: AppTheme.shared.hidePreviews ? String(localized: "New message") : sms.body,
                    category: sms.otp != nil ? "smsCode" : "sms",
                    thread: key,
                    info: ["addr": sms.addr, "code": sms.otp ?? ""],
                    badge: totalUnread
                )
            }
            if let code = sms.otp {
                lastCode = LastCode(code: code, from: who, at: Date())
                if AppTheme.shared.autoCopyCode && isForeground { UIPasteboard.general.string = code }
                alert = (title: who, body: code)
            }
        }
        saveExtras()
        notifier.setBadge(totalUnread)
        if let alert {
            refreshActivity(alert: alert)
            // Take the code off the Dynamic Island again after a while.
            DispatchQueue.main.asyncAfter(deadline: .now() + 605) { [weak self] in
                self?.refreshActivity()
            }
        }
    }

    /// A text can arrive twice: once live and once from the history sync. Only a live and a
    /// history copy are treated as the same message, never two history entries.
    private func isDuplicate(_ sms: Sms) -> Bool {
        // "live-" (pushed by Android) and "local-" (typed here) ids are made up on the way;
        // history entries carry the real database id.
        func synthetic(_ id: String) -> Bool { id.hasPrefix("live-") || id.hasPrefix("local-") }
        let isSynthetic = synthetic(sms.id)
        let key = Self.key(for: sms.addr)
        return messages.contains { other in
            if other.id == sms.id { return true }
            return synthetic(other.id) != isSynthetic
                && Self.key(for: other.addr) == key
                && other.body == sms.body
                && other.incoming == sms.incoming
                && abs(other.ts - sms.ts) < 300_000
        }
    }

    private func handleStatus(_ message: [String: Any]) {
        battery = (message["battery"] as? NSNumber)?.intValue
        charging = (message["charging"] as? Bool) ?? false
        let items = (message["sims"] as? [[String: Any]]) ?? []
        simSignals = items.map {
            TwinLineAttributes.SimSignal(
                slot: ($0["slot"] as? NSNumber)?.intValue ?? 0,
                level: min(4, max(0, ($0["level"] as? NSNumber)?.intValue ?? 0)),
                carrier: ($0["carrier"] as? String) ?? "",
                inService: ($0["service"] as? Bool) ?? true
            )
        }
        refreshActivity()
        if let level = battery {
            if level <= 15, !charging, !batteryAlerted {
                batteryAlerted = true
                if notifyBattery {
                    notifier.notify(
                        title: String(localized: "Android battery is low"),
                        body: "\(level)%",
                        urgent: true)
                }
            } else if level > 25 || charging {
                batteryAlerted = false
            }
        }
    }

    private func handleCall(_ message: [String: Any]) {
        let state = (message["state"] as? String) ?? ""
        let number = message["number"] as? String
        lastCallEvent = state + " " + (number ?? "-")
        let ts = (message["ts"] as? NSNumber)?.int64Value ?? Self.nowMs()

        switch state {
        case "ringing":
            let isNew = activeCall == nil
            let n = number ?? activeCall?.number
            let who = (message["name"] as? String) ?? n.flatMap { name(for: $0) } ?? activeCall?.name
            activeCall = ActiveCall(
                number: n,
                name: who,
                incoming: true,
                answered: false,
                ts: activeCall?.ts ?? ts,
                connectedAt: nil
            )
            callInfo = CallInfo(title: who ?? n ?? "", state: "ringing", since: nil)
            callManager.reportIncoming(number: n, name: who)
            var alert: (title: String, body: String)?
            if isNew {
                alert = (title: String(localized: "Incoming call"), body: who ?? n ?? "")
            }
            refreshActivity(alert: alert)

        case "active":
            if activeCall == nil {
                let n = number ?? pendingDial
                activeCall = ActiveCall(
                    number: n,
                    name: n.flatMap { name(for: $0) },
                    incoming: false,
                    answered: true,
                    ts: ts,
                    connectedAt: Date()
                )
            } else if var call = activeCall {
                call.answered = true
                call.connectedAt = call.connectedAt ?? Date()
                activeCall = call
            }
            if let call = activeCall {
                callInfo = CallInfo(
                    title: call.name ?? call.number ?? callInfo?.title ?? "",
                    state: "active",
                    since: call.connectedAt
                )
            }
            callManager.reportActive()
            refreshActivity()
            updateAudio()

        case "idle":
            if let call = activeCall {
                let record = CallRecord(
                    number: call.number ?? "",
                    name: call.name,
                    ts: call.ts,
                    incoming: call.incoming,
                    missed: call.incoming && !call.answered
                )
                if record.missed, notifyMissed {
                    notifier.notify(
                        title: String(localized: "Missed call"),
                        body: record.name ?? record.number,
                        category: "missed",
                        info: ["addr": record.number])
                }
                calls.insert(record, at: 0)
                if calls.count > 500 { calls.removeLast(calls.count - 500) }
                scheduleSave()
            }
            activeCall = nil
            pendingDial = nil
            callInfo = nil
            callManager.reportEnded()
            refreshActivity()
            updateAudio()

        default:
            break
        }
    }

    private func handleResult(_ message: [String: Any]) {
        guard let re = message["re"] as? String else { return }
        let ok = (message["ok"] as? Bool) ?? false
        let reason = (message["err"] as? String) ?? ""

        if let messageID = sendRequests.removeValue(forKey: re), !ok {
            failedMessageIDs.insert(messageID)
        }
        if re == dialRequestID {
            dialRequestID = nil
            if !ok {
                callManager.reportFailed()
                callInfo = nil
                activeCall = nil
                pendingDial = nil
                errorMessage = String(localized: "The call could not be placed.") + " " + reason
                refreshActivity()
            }
        }
    }

    // MARK: Actions

    func dial(_ number: String) {
        let clean = Self.cleanNumber(number)
        guard !clean.isEmpty else { return }
        guard ble.isLinked else {
            errorMessage = String(localized: "The other phone is out of reach.")
            return
        }
        callInfo = CallInfo(title: name(for: clean) ?? clean, state: "dialing", since: nil)
        callManager.startOutgoing(number: clean)
    }

    func endCall() {
        callManager.requestEnd()
        // If Android never confirms (link lost), do not leave the call screen stuck.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, self.activeCall == nil || self.link != .linked else { return }
            self.callInfo = nil
        }
    }

    func answerCall() {
        callManager.requestAnswer()
    }

    private func sendDial(_ number: String) {
        let id = UUID().uuidString
        dialRequestID = id
        pendingDial = number
        ble.send(["t": "dial", "number": number, "sub": defaultSim, "id": id])
    }

    func sendSms(to number: String, body: String, sub: Int) {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let to = Self.cleanNumber(number)
        guard !to.isEmpty else {
            errorMessage = String(localized: "You can't reply to this sender.")
            return
        }
        guard ble.isLinked else {
            errorMessage = String(localized: "The other phone is out of reach.")
            return
        }
        let messageID = "local-" + UUID().uuidString
        let requestID = UUID().uuidString
        messages.append(
            Sms(id: messageID, addr: number, name: nil, body: text, ts: Self.nowMs(), incoming: false, sub: sub, otp: nil)
        )
        sendRequests[requestID] = messageID
        ble.send(["t": "send_sms", "to": to, "body": text, "sub": sub, "id": requestID])
        scheduleSave()
    }

    // MARK: Lookups used by the UI

    func conversations() -> [Conversation] {
        var groups: [String: [Sms]] = [:]
        for sms in messages {
            groups[Self.key(for: sms.addr), default: []].append(sms)
        }
        return groups
            .map { key, items in
                Conversation(id: key, addr: items[items.count - 1].addr, title: title(for: items), messages: items)
            }
            .sorted {
                let a = pinned.contains($0.id), b = pinned.contains($1.id)
                if a != b { return a }
                return $0.last.ts > $1.last.ts
            }
    }

    // MARK: Conversation extras

    var totalUnread: Int { unread.values.reduce(0, +) }

    func unreadCount(_ key: String) -> Int { unread[key] ?? 0 }

    func markRead(_ addr: String) {
        let key = Self.key(for: addr)
        if unread[key] != nil {
            unread[key] = nil
            saveExtras()
        }
        notifier.clear(thread: key)
        notifier.setBadge(totalUnread)
    }

    func markAllRead() {
        unread = [:]
        saveExtras()
        notifier.setBadge(0)
    }

    func togglePin(_ key: String) {
        if pinned.contains(key) { pinned.remove(key) } else { pinned.insert(key) }
        saveExtras()
    }

    func toggleMute(_ key: String) {
        if muted.contains(key) { muted.remove(key) } else { muted.insert(key) }
        saveExtras()
    }

    func toggleFavorite(_ id: Int64) {
        if favorites.contains(id) { favorites.remove(id) } else { favorites.insert(id) }
        saveExtras()
    }

    func deleteConversation(_ key: String) {
        messages.removeAll { Self.key(for: $0.addr) == key }
        unread[key] = nil
        pinned.remove(key)
        muted.remove(key)
        saveExtras()
        scheduleSave()
        notifier.setBadge(totalUnread)
    }

    func deleteMessage(_ id: String) {
        messages.removeAll { $0.id == id }
        scheduleSave()
    }

    /// The newest verification codes, for the codes screen.
    func recentCodes() -> [Sms] {
        Array(messages.filter { $0.otp != nil && $0.incoming }.sorted { $0.ts > $1.ts }.prefix(40))
    }

    func setNotify(_ name: String, _ on: Bool) {
        switch name {
        case "Messages": notifyMessages = on
        case "Battery": notifyBattery = on
        case "Away": notifyAway = on
        default: notifyMissed = on
        }
        UserDefaults.standard.set(on, forKey: "notify" + name)
    }

    func setTemplates(_ list: [String]) {
        templates = list
        saveExtras()
    }

    private func replyFromNotification(_ addr: String, _ text: String) {
        let task = UIApplication.shared.beginBackgroundTask(withName: "reply")
        let sub = defaultSim
        if ble.isLinked {
            sendSms(to: addr, body: text, sub: sub)
            markRead(addr)
        } else {
            notifier.notify(
                title: String(localized: "Reply not sent"),
                body: String(localized: "The other phone is out of reach."))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    private func loadExtras() {
        let d = UserDefaults.standard
        pinned = Set(d.stringArray(forKey: "pinned") ?? [])
        muted = Set(d.stringArray(forKey: "muted") ?? [])
        unread = (d.dictionary(forKey: "unread") as? [String: Int]) ?? [:]
        favorites = Set(((d.array(forKey: "favorites") as? [Int]) ?? []).map { Int64($0) })
        templates = d.stringArray(forKey: "templates") ?? [
            String(localized: "OK, thanks"),
            String(localized: "I'll call you back soon"),
            String(localized: "I'm busy right now"),
            String(localized: "On my way"),
        ]
        notifyMessages = d.object(forKey: "notifyMessages") as? Bool ?? true
        notifyBattery = d.object(forKey: "notifyBattery") as? Bool ?? true
        notifyAway = d.object(forKey: "notifyAway") as? Bool ?? true
        notifyMissed = d.object(forKey: "notifyMissed") as? Bool ?? true
    }

    private func saveExtras() {
        let d = UserDefaults.standard
        d.set(Array(pinned), forKey: "pinned")
        d.set(Array(muted), forKey: "muted")
        d.set(unread, forKey: "unread")
        d.set(favorites.map { Int($0) }, forKey: "favorites")
        d.set(templates, forKey: "templates")
    }

    func messages(for addr: String) -> [Sms] {
        let key = Self.key(for: addr)
        return messages.filter { Self.key(for: $0.addr) == key }
    }

    func title(forAddress addr: String) -> String {
        title(for: messages(for: addr), fallback: addr)
    }

    private func title(for items: [Sms], fallback: String = "") -> String {
        let address = items.last?.addr ?? fallback
        if let known = name(for: address) { return known }
        if let named = items.last(where: { $0.name != nil })?.name { return named }
        return address
    }

    func name(for number: String) -> String? {
        contactIndex[Self.key(for: number)]
    }

    private func rebuildContactIndex() {
        var index: [String: String] = [:]
        for contact in contacts {
            for number in contact.nums {
                index[Self.key(for: number)] = contact.name
            }
        }
        contactIndex = index
    }

    // MARK: Live Activity

    private func refreshActivity(alert: (title: String, body: String)? = nil) {
        guard pairing != nil else {
            liveActivity.end()
            return
        }

        var code: String?
        var codeFrom: String?
        if islandCode, let last = lastCode, Date().timeIntervalSince(last.at) < 600 {
            code = last.code
            codeFrom = last.from
        }

        var callState: String?
        var callTitle: String?
        var callStart: Date?
        if islandCall, let call = activeCall {
            let connected = call.answered || !call.incoming
            callState = connected ? "active" : "ringing"
            callTitle = call.name ?? call.number ?? ""
            callStart = connected ? (call.connectedAt ?? Date()) : nil
        }

        let state = TwinLineAttributes.ContentState(
            linked: link == .linked,
            device: androidName ?? pairing?.androidName ?? "Android",
            battery: battery,
            charging: charging,
            sims: simSignals,
            showBattery: islandBattery,
            showSignal: islandSignal,
            showCarrier: islandCarrier,
            showDevice: islandDevice,
            callState: callState,
            callTitle: callTitle,
            callStart: callStart,
            code: code,
            codeFrom: codeFrom
        )
        liveActivity.sync(
            state,
            enabled: liveActivityEnabled,
            canStart: isForeground && link == .linked,
            alert: alert
        )
    }

    // MARK: Persistence

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            Persistence.save(
                Snapshot(sms: self.messages, contacts: self.contacts, sims: self.sims, calls: self.calls)
            )
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    // MARK: Helpers

    static func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }

    /// Keeps digits (also Persian and Arabic ones, converted to 0-9) plus + * #.
    static func cleanNumber(_ text: String) -> String {
        var out = ""
        for ch in text {
            if ch == "+" || ch == "*" || ch == "#" {
                out.append(ch)
            } else if let digit = ch.wholeNumberValue, digit < 10 {
                out.append(String(digit))
            }
        }
        return out
    }

    /// Same person, different formatting: compare the last 10 digits. Sender names such as
    /// "MyBank" are compared as text.
    static func key(for address: String) -> String {
        if address.contains(where: { $0.isLetter }) { return address.lowercased() }
        let digits = cleanNumber(address).filter { $0 != "+" && $0 != "*" && $0 != "#" }
        return String(digits.suffix(10))
    }
}
