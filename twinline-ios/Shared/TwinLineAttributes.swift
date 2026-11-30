import ActivityKit
import Foundation

/// Shared by the app and the widget extension that draws the Live Activity
/// (Dynamic Island and Lock Screen).
struct TwinLineAttributes: ActivityAttributes {
    struct SimSignal: Codable, Hashable {
        var slot: Int
        /// 0...4
        var level: Int
        var carrier: String
        var inService: Bool
    }

    struct ContentState: Codable, Hashable {
        var linked: Bool
        var device: String
        /// Battery percentage of the Android phone, nil when unknown.
        var battery: Int?
        var charging: Bool
        var sims: [SimSignal]
        /// What the user chose to show (set in Settings).
        var showBattery: Bool = true
        var showSignal: Bool = true
        var showCarrier: Bool = true
        var showDevice: Bool = true
        /// "ringing" or "active"; nil when there is no call.
        var callState: String?
        var callTitle: String?
        /// When the call became active, for the running timer.
        var callStart: Date?
        /// Latest one-time code (only kept for a few minutes).
        var code: String?
        var codeFrom: String?

        // MARK: New in 0.2

        /// Texts that arrived while the app was away, for the little counter.
        var unread: Int = 0
        /// The sender of the newest text, for the ticker.
        var lastFrom: String?
        /// The first words of the newest text.
        var lastText: String?
        /// How many one-time codes are still remembered.
        var codesWaiting: Int = 0
        /// Seconds the link has been up, for the "connected for" label.
        var linkedSince: Date?
        /// "good", "weak" or "lost": drives the colour of the connection glyph.
        var signalQuality: String = "good"
        /// Names of texts the user scheduled, so the island can say one is waiting.
        var pendingScheduled: Int = 0
    }

    var name: String
}
