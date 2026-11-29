import ActivityKit
import Foundation

/// Shared by the app and the widget extension that draws the Live Activity
/// (Dynamic Island and Lock Screen).
struct TwinLineAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var linked: Bool
        var device: String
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
