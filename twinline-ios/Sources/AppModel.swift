import Foundation
import Observation
import UIKit
import ActivityKit
import AVFoundation
import AudioToolbox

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

/// Everything the hub, the stats sheet and the island need at a glance.
struct HubSnapshot {
    var unread: Int
    var conversations: Int
    var codesToday: Int
    var callsToday: Int
    var missedToday: Int
    var starred: Int
    var notes: Int
    var scheduled: Int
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
    var callInfo: CallInfo?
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

    // MARK: New in 0.2

    /// Private notes the user keeps about people.
    var notes: [Note] = []
    /// When the phones connected and dropped.
    var linkLog: [LinkEvent] = []
    /// Texts waiting for their time.
    var scheduled: [ScheduledMessage] = []
    /// Senders whose texts are kept quiet (still stored, never announced).
    var blocked: [String] = []
    /// One-tap replies shown above the keyboard.
    var quickReplies: [String] = [
        String(localized: "On my way"),
        String(localized: "Call me"),
        String(localized: "I'll call you later"),
        String(localized: "Thanks!"),
        String(localized: "Yes"),
        String(localized: "No"),
    ]
    /// The thread a notification asked us to open, and whether to focus the field.
    var pendingOpenThread: String?
    var pendingReplyFocus = false
    /// A code the user copied from a notification, shown as a toast.
    var toast: String?
    /// When the current link came up, for the "connected for" label.
    var linkedSince: Date?
    /// Set while the user searches inside the app.
    var searchTick = 0
    var islandUnread = true
    var islandTicker = true
    var islandCodes = true
    var islandLink = true
    var islandQuality = true
    var islandScheduled = true
    var islandUnreadCount = true
    var islandShowCodeDigits = 0
    /// 0 = full code, 1 = last four, 2 = hidden
    var codeMask = 0
    var quietHoursEnabled = false
    var quietFrom = 23
    var quietTo = 7
    /// Keep every text but the newest N per conversation (0 = keep all).
    var historyLimit = 0
    var notifyOnLinkLost = true
    var autoReadOnOpen = true
    /// A soft chime when a code arrives while the app is open.
    var codeChime = true
    /// Show the newest text in the island ticker.
    /// Last time a code arrived, to throttle the chime.
    @ObservationIgnored private var lastChime = Date.distantPast
    @ObservationIgnored private var quietTimer: Timer?
    @ObservationIgnored private var scheduledTimer: Timer?
    @ObservationIgnored private var unreadSeen: Set<String> = []
    /// The conversation that is on screen, used to mark texts read as they arrive.
    var openThread: String?
    @ObservationIgnored private var toastWork: DispatchWorkItem?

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

    private init() {
        let snapshot = Persistence.load()
        messages = snapshot.sms
        contacts = snapshot.contacts
        sims = snapshot.sims
        calls = snapshot.calls
        notes = snapshot.notes
        linkLog = snapshot.linkLog
        scheduled = snapshot.scheduled
        blocked = snapshot.blocked
        if !snapshot.quickReplies.isEmpty { quickReplies = snapshot.quickReplies }
        defaultSim = UserDefaults.standard.object(forKey: "defaultSim") as? Int ?? -1
        liveActivityEnabled = UserDefaults.standard.object(forKey: "liveActivity") as? Bool ?? true
        for key in ["Battery", "Signal", "Carrier", "Device", "Call", "Code"] {
            let value = UserDefaults.standard.object(forKey: "island" + key) as? Bool ?? true
            setIsland(key, value, save: false)
        }
        for key in ["Unread", "Ticker", "Codes", "Link", "Quality", "Scheduled", "UnreadCount"] {
            let value = UserDefaults.standard.object(forKey: "island" + key) as? Bool ?? true
            setIsland(key, value, save: false)
        }
        codeMask = UserDefaults.standard.object(forKey: "codeMask") as? Int ?? 0
        quietHoursEnabled = UserDefaults.standard.bool(forKey: "quietHours")
        quietFrom = UserDefaults.standard.object(forKey: "quietFrom") as? Int ?? 23
        quietTo = UserDefaults.standard.object(forKey: "quietTo") as? Int ?? 7
        historyLimit = UserDefaults.standard.object(forKey: "historyLimit") as? Int ?? 0
        notifyOnLinkLost = UserDefaults.standard.object(forKey: "notifyLinkLost") as? Bool ?? true
        autoReadOnOpen = UserDefaults.standard.object(forKey: "autoRead") as? Bool ?? true
        codeChime = UserDefaults.standard.object(forKey: "codeChime") as? Bool ?? true
        callAudioEnabled = UserDefaults.standard.object(forKey: "callAudio") as? Bool ?? true
        androidSpeaker = UserDefaults.standard.object(forKey: "androidSpeaker") as? Bool ?? true
        pairing = PairingStore.load()
        rebuildContactIndex()
        notifier.setup()
        wireNotifier()
        wireCalls()
        wireBLE()
        startScheduler()
        if let pairing { ble.start(pairing: pairing) }
    }

    private func wireNotifier() {
        notifier.onOpenThread = { [weak self] thread in
            self?.pendingReplyFocus = false
            self?.pendingOpenThread = thread
        }
        notifier.onReplyThread = { [weak self] thread in
            self?.pendingReplyFocus = true
            self?.pendingOpenThread = thread
        }
        notifier.onCopyCode = { [weak self] code in
            self?.toast = String(format: String(localized: "Code copied: %@"), code)
            self?.clearToastSoon()
        }
        notifier.onCallBack = { [weak self] number in
            self?.dial(number)
        }
    }

    // MARK: Wiring

    private func wireBLE() {
        ble.onState = { [weak self] state in
            guard let self else { return }
            let wasLinked = self.link == .linked
            self.link = state
            if state == .bluetoothOff || state == .unauthorized {
                self.refreshActivity()
            }
            if wasLinked != (state == .linked) {
                if state == .linked {
                    self.linkedSince = Date()
                    self.logLink("linked", detail: self.androidName ?? self.pairing?.androidName)
                } else if wasLinked {
                    self.linkedSince = nil
                    self.logLink("lost")
                    if self.notifyOnLinkLost {
                        self.notifier.notifyLinkLost(device: self.androidName ?? self.pairing?.androidName ?? "Android")
                    }
                }
                self.refreshActivity()
                if self.isForeground {
                    if state == .linked { AppTheme.shared.success() } else { AppTheme.shared.warning() }
                }
            }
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
        // A call that is still open after a relaunch is over: clear it before the island updates.
        if callInfo != nil, activeCall == nil { callInfo = nil }
        refreshActivity()
        if link == .linked { syncSms() }
        runScheduledIfDue()
        refreshBadge()
    }

    func appLeftForeground() {
        isForeground = false
        // The thread that was on screen is no longer open.
        openThread = nil
        refreshBadge()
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
        notes = []
        linkLog = []
        scheduled = []
        blocked = []
        linkedSince = nil
        contactIndex = [:]
        activeCall = nil
        lastCode = nil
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
        case "Unread": islandUnread = on
        case "Ticker": islandTicker = on
        case "Codes": islandCodes = on
        case "Link": islandLink = on
        case "Quality": islandQuality = on
        case "Scheduled": islandScheduled = on
        case "UnreadCount": islandUnreadCount = on
        default: islandCode = on
        }
        if save {
            UserDefaults.standard.set(on, forKey: "island" + key)
            refreshActivity()
        }
    }

    func setCodeMask(_ value: Int) {
        codeMask = value
        UserDefaults.standard.set(value, forKey: "codeMask")
        refreshActivity()
    }

    func setQuietHours(enabled: Bool, from: Int? = nil, to: Int? = nil) {
        quietHoursEnabled = enabled
        if let from { quietFrom = from }
        if let to { quietTo = to }
        UserDefaults.standard.set(enabled, forKey: "quietHours")
        UserDefaults.standard.set(quietFrom, forKey: "quietFrom")
        UserDefaults.standard.set(quietTo, forKey: "quietTo")
    }

    func setHistoryLimit(_ limit: Int) {
        historyLimit = limit
        UserDefaults.standard.set(limit, forKey: "historyLimit")
        trimHistory()
        scheduleSave()
    }

    func setNotifyOnLinkLost(_ on: Bool) {
        notifyOnLinkLost = on
        UserDefaults.standard.set(on, forKey: "notifyLinkLost")
    }

    func setAutoReadOnOpen(_ on: Bool) {
        autoReadOnOpen = on
        UserDefaults.standard.set(on, forKey: "autoRead")
    }

    func setCodeChime(_ on: Bool) {
        codeChime = on
        UserDefaults.standard.set(on, forKey: "codeChime")
    }

    /// A short burst for the hub's refresh button.
    func refreshNow() {
        AppTheme.shared.tap(.medium)
        syncAll()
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
                    self.audioStats = "heard \(self.callAudio.packetsIn) packets, sent \(self.callAudio.packetsOut)"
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
        if let name { androidName = name }
        if linkedSince == nil { linkedSince = Date() }
        refreshActivity()
        syncAll()
        runScheduledIfDue()
    }

    private func handleUnlinked() {
        // The Android phone keeps the call going; only our own dialling screen goes away.
        if callInfo?.state == "dialing" { callInfo = nil }
        if callInfo?.state == "ringing" { callInfo = nil }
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
        for var sms in new where !isDuplicate(sms) {
            // A text in a conversation the user archived stays archived, and one that
            // comes in while the thread is open is already read.
            if let archived = messages.first(where: { Self.key(for: $0.addr) == Self.key(for: sms.addr) })?.archived {
                sms.archived = archived
            }
            sms.read = !sms.incoming || (isForeground && autoReadOnOpen && openThread == Self.key(for: sms.addr))
            messages.append(sms)
            added.append(sms)
        }
        guard !added.isEmpty else { return }
        messages.sort { $0.ts < $1.ts }
        trimHistory()
        scheduleSave()
        refreshBadge()

        guard live else { return }
        var alert: (title: String, body: String)?
        for sms in added where sms.incoming {
            let who = sms.name ?? name(for: sms.addr) ?? sms.addr
            let quiet = isQuietNow() || blocked.contains(Self.key(for: sms.addr))
            if !quiet {
                notifier.notifyMessage(
                    title: who,
                    body: sms.body,
                    thread: Self.key(for: sms.addr),
                    code: sms.otp,
                    previewHidden: AppTheme.shared.hidePreviews
                )
            }
            if isForeground {
                AppTheme.shared.tap(sms.otp == nil ? .light : .medium)
            }
            if let code = sms.otp {
                lastCode = LastCode(code: code, from: who, at: Date())
                if AppTheme.shared.autoCopyCode && isForeground {
                    UIPasteboard.general.string = code
                    toast = String(format: String(localized: "Code copied: %@"), code)
                    clearToastSoon()
                }
                if codeChime { chime() }
                alert = (title: who, body: code)
            }
        }
        if let alert {
            refreshActivity(alert: alert)
            // Take the code off the Dynamic Island again after a while.
            DispatchQueue.main.asyncAfter(deadline: .now() + 605) { [weak self] in
                self?.refreshActivity()
            }
        } else {
            refreshActivity()
        }
    }

    /// A very short system sound for a code that arrives while the app is open.
    private func chime() {
        guard Date().timeIntervalSince(lastChime) > 2 else { return }
        lastChime = Date()
        AudioServicesPlaySystemSound(1057)
    }

    /// Quiet hours: no banners, no sounds. The texts are still stored.
    private func isQuietNow() -> Bool {
        guard quietHoursEnabled else { return false }
        let hour = Calendar.current.component(.hour, from: Date())
        if quietFrom <= quietTo { return hour >= quietFrom && hour < quietTo }
        return hour >= quietFrom || hour < quietTo
    }

    func clearToastSoon() {
        toastWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.smooth) { self?.toast = nil }
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: work)
    }

    /// Keeps the newest `historyLimit` texts per conversation when the user asked for a limit.
    private func trimHistory() {
        guard historyLimit > 0 else {
            if messages.count > 5000 { messages.removeFirst(messages.count - 5000) }
            return
        }
        var counts: [String: Int] = [:]
        var keep: [Sms] = []
        for sms in messages.reversed() {
            let key = Self.key(for: sms.addr)
            let n = counts[key, default: 0]
            if n < historyLimit || sms.starred {
                keep.append(sms)
                counts[key] = n + 1
            }
        }
        messages = keep.reversed()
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
            guard synthetic(other.id) != isSynthetic,
                  Self.key(for: other.addr) == key,
                  other.body == sms.body,
                  other.incoming == sms.incoming,
                  abs(other.ts - sms.ts) < 300_000
            else { return false }
            // The history copy wins: it carries the real database id, so the next sync
            // does not bring the same text a third time.
            if isSynthetic, !synthetic(other.id) {
                adopt(other, flagsFrom: sms)
            }
            return true
        }
    }

    /// Replaces the synthetic copy of a text with the history copy, keeping the user's flags.
    private func adopt(_ history: Sms, flagsFrom live: Sms) {
        guard let index = messages.firstIndex(where: { $0.id == history.id }) else { return }
        var copy = history
        copy.starred = live.starred || history.starred
        copy.read = live.read && history.read
        copy.archived = live.archived || history.archived
        messages[index] = copy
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
                    missed: call.incoming && !call.answered,
                    seconds: call.connectedAt.map { Int(Date().timeIntervalSince($0)) }
                )
                calls.insert(record, at: 0)
                if calls.count > 500 { calls.removeLast(calls.count - 500) }
                if record.missed {
                    let who = record.name ?? record.number
                    notifier.notifyMissedCall(name: who, number: record.number, thread: Self.key(for: record.number))
                }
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
            .sorted { $0.last.ts > $1.last.ts }
    }

    /// Conversations the user archived are kept out of the list until they are restored.
    func activeConversations() -> [Conversation] {
        conversations().filter { !$0.archived }
    }

    func archivedConversations() -> [Conversation] {
        conversations().filter(\.archived)
    }

    /// Every text that matches a search, newest first, with the conversation title.
    func search(_ query: String) -> [Sms] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return [] }
        let digits = Self.cleanNumber(text)
        return messages.reversed().filter { sms in
            sms.body.localizedCaseInsensitiveContains(text)
                || (sms.name ?? "").localizedCaseInsensitiveContains(text)
                || (sms.otp ?? "") == text
                || (!digits.isEmpty && Self.cleanNumber(sms.addr).contains(digits))
        }
    }

    func starredMessages() -> [Sms] {
        messages.reversed().filter(\.starred)
    }

    func notes(for key: String) -> [Note] {
        notes.filter { $0.key == key }.sorted { $0.updated > $1.updated }
    }

    /// Unread texts across every conversation the user has not archived.
    var unreadTotal: Int {
        messages.filter { $0.incoming && !$0.read && !$0.archived }.count
    }

    /// The newest text that is still unread, for the island ticker.
    var newestUnread: Sms? {
        messages.last { $0.incoming && !$0.read && !$0.archived }
    }

    func markRead(_ key: String) {
        var changed = false
        for i in messages.indices where Self.key(for: messages[i].addr) == key && messages[i].incoming && !messages[i].read {
            messages[i].read = true
            changed = true
        }
        guard changed else { return }
        scheduleSave()
        refreshBadge()
        refreshActivity()
    }

    func markAllRead() {
        for i in messages.indices where !messages[i].read { messages[i].read = true }
        scheduleSave()
        refreshBadge()
        refreshActivity()
    }

    func setStarred(_ sms: Sms, _ on: Bool) {
        guard let index = messages.firstIndex(where: { $0.id == sms.id }) else { return }
        messages[index].starred = on
        scheduleSave()
        AppTheme.shared.selection()
    }

    func setArchived(_ key: String, _ on: Bool) {
        for i in messages.indices where Self.key(for: messages[i].addr) == key {
            messages[i].archived = on
        }
        scheduleSave()
        AppTheme.shared.tap()
    }

    func deleteConversation(_ key: String) {
        messages.removeAll { Self.key(for: $0.addr) == key }
        scheduleSave()
        refreshBadge()
        refreshActivity()
        AppTheme.shared.warning()
    }

    func deleteMessage(_ sms: Sms) {
        messages.removeAll { $0.id == sms.id }
        scheduleSave()
        refreshBadge()
    }

    /// Keeps the app icon badge equal to the unread count.
    func refreshBadge() {
        let count = unreadTotal
        UNUserNotificationCenter.current().setBadgeCount(count) { _ in }
    }

    // MARK: Notes

    func saveNote(key: String, title: String, body: String, id: UUID?) {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            if let id { notes.removeAll { $0.id == id } }
            scheduleSave()
            return
        }
        if let id, let index = notes.firstIndex(where: { $0.id == id }) {
            notes[index].body = text
            notes[index].title = title
            notes[index].updated = Date()
        } else {
            notes.insert(Note(key: key, title: title, body: text, updated: Date()), at: 0)
        }
        scheduleSave()
        AppTheme.shared.success()
    }

    func deleteNote(_ note: Note) {
        notes.removeAll { $0.id == note.id }
        scheduleSave()
    }

    // MARK: Blocking

    func isBlocked(_ addr: String) -> Bool { blocked.contains(Self.key(for: addr)) }

    func setBlocked(_ addr: String, _ on: Bool) {
        let key = Self.key(for: addr)
        if on {
            if !blocked.contains(key) { blocked.append(key) }
        } else {
            blocked.removeAll { $0 == key }
        }
        scheduleSave()
        AppTheme.shared.tap()
    }

    // MARK: Quick replies

    func saveQuickReplies(_ items: [String]) {
        let clean = items.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        quickReplies = Array(clean.prefix(8))
        scheduleSave()
    }

    // MARK: Scheduled texts

    func scheduleSms(to addr: String, body: String, sub: Int, at date: Date) {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        scheduled.append(ScheduledMessage(addr: addr, body: text, sub: sub, due: date))
        scheduled.sort { $0.due < $1.due }
        scheduleSave()
        AppTheme.shared.success()
        refreshActivity()
    }

    func cancelScheduled(_ item: ScheduledMessage) {
        scheduled.removeAll { $0.id == item.id }
        scheduleSave()
        refreshActivity()
    }

    private func startScheduler() {
        scheduledTimer?.invalidate()
        scheduledTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            self?.runScheduledIfDue()
        }
    }

    /// Sends every scheduled text whose time has come, but only while the phones are linked.
    func runScheduledIfDue() {
        guard link == .linked, !scheduled.isEmpty else { return }
        let due = scheduled.filter { $0.due <= Date() }
        guard !due.isEmpty else { return }
        for item in due {
            sendSms(to: item.addr, body: item.body, sub: item.sub)
            scheduled.removeAll { $0.id == item.id }
        }
        scheduleSave()
        refreshActivity()
    }

    // MARK: Link journal

    private func logLink(_ kind: String, detail: String? = nil) {
        linkLog.insert(LinkEvent(date: Date(), kind: kind, detail: detail), at: 0)
        if linkLog.count > 300 { linkLog.removeLast(linkLog.count - 300) }
        scheduleSave()
    }

    /// How long the current link has been up, for Settings and the island.
    var linkUptime: TimeInterval? {
        guard link == .linked, let linkedSince else { return nil }
        return Date().timeIntervalSince(linkedSince)
    }

    // MARK: Stats

    func stats() -> HubSnapshot {
        let cal = Calendar.current
        let today = messages.filter { cal.isDateInToday($0.date) }
        let callsToday = calls.filter { cal.isDateInToday($0.date) }
        return HubSnapshot(
            unread: unreadTotal,
            conversations: activeConversations().count,
            codesToday: today.filter { $0.otp != nil }.count,
            callsToday: callsToday.count,
            missedToday: callsToday.filter(\.missed).count,
            starred: messages.filter(\.starred).count,
            notes: notes.count,
            scheduled: scheduled.count
        )
    }

    /// Messages per day for the last seven days, oldest first.
    func weeklyVolume() -> [(Date, Int)] {
        let cal = Calendar.current
        return (0..<7).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: Date()) else { return nil }
            let count = messages.filter { cal.isDate($0.date, inSameDayAs: day) }.count
            return (day, count)
        }
    }

    /// The people who wrote the most in the last 30 days.
    func topSenders(limit: Int = 5) -> [(String, Int)] {
        let cutoff = Date().addingTimeInterval(-30 * 86_400)
        var counts: [String: Int] = [:]
        for sms in messages where sms.incoming && sms.date > cutoff {
            let key = Self.key(for: sms.addr)
            counts[key, default: 0] += 1
        }
        return counts
            .sorted { $0.value > $1.value }
            .prefix(limit)
            .map { (name(for: $0.key) ?? $0.key, $0.value) }
    }

    // MARK: Backup

    /// Writes the whole store to a file in the app's Documents folder and returns it,
    /// so the share sheet can hand it to Files or AirDrop.
    func writeBackup() -> URL? {
        guard let data = Persistence.exportData() else { return nil }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let stamp = Date().formatted(.iso8601.year().month().day().dateSeparator(.dash))
        let url = dir.appendingPathComponent("TwinLine-backup-\(stamp).json")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    /// Empties the local store but keeps the pairing.
    func deleteLocalHistory() {
        messages = []
        calls = []
        notes = []
        linkLog = []
        scheduled = []
        Persistence.clear()
        refreshBadge()
        refreshActivity()
        AppTheme.shared.warning()
    }

    var storeSize: Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: Persistence.fileURL.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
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
        // Bluetooth off, permission refused: there is nothing worth an island for.
        if link == .bluetoothOff || link == .unauthorized {
            liveActivity.end()
            return
        }

        var code: String?
        var codeFrom: String?
        if islandCode, let last = lastCode, Date().timeIntervalSince(last.at) < 600 {
            code = masked(last.code)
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

        let newest = newestUnread
        let newestWho = newest.map { $0.name ?? name(for: $0.addr) ?? $0.addr }
        let quality: String
        if link != .linked {
            quality = "lost"
        } else if let worst = simSignals.map(\.level).min(), worst <= 1 {
            quality = "weak"
        } else {
            quality = "good"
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
            codeFrom: codeFrom,
            unread: islandUnread ? unreadTotal : 0,
            lastFrom: islandTicker ? newestWho : nil,
            lastText: (islandTicker && islandUnreadCount) ? newest?.body : nil,
            codesWaiting: islandCodes ? codesWaiting : 0,
            linkedSince: islandLink ? linkedSince : nil,
            signalQuality: islandQuality ? quality : "good",
            pendingScheduled: islandScheduled ? scheduled.count : 0
        )
        liveActivity.sync(
            state,
            enabled: liveActivityEnabled,
            canStart: isForeground && link == .linked,
            alert: alert
        )
    }

    /// Codes from the last ten minutes that are still worth showing.
    private var codesWaiting: Int {
        guard let last = lastCode, Date().timeIntervalSince(last.at) < 600 else { return 0 }
        return 1
    }

    /// The user can ask the island to hide the digits of a code.
    private func masked(_ code: String) -> String {
        switch codeMask {
        case 1: return String(repeating: "•", count: max(0, code.count - 4)) + code.suffix(4)
        case 2: return String(repeating: "•", count: code.count)
        default: return code
        }
    }

    // MARK: Persistence

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            var snapshot = Snapshot(sms: self.messages, contacts: self.contacts, sims: self.sims, calls: self.calls)
            snapshot.notes = self.notes
            snapshot.linkLog = self.linkLog
            snapshot.scheduled = self.scheduled
            snapshot.blocked = self.blocked
            snapshot.quickReplies = self.quickReplies
            Persistence.save(snapshot)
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
