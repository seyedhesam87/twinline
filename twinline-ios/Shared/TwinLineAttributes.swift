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
    }

    var name: String
}
