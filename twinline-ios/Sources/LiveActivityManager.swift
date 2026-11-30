import ActivityKit
import Foundation

/// Starts, updates and ends the Live Activity.
///
/// Apple only lets an app START a Live Activity while it is in the foreground, but it can
/// UPDATE one from the background (we get background time from Bluetooth events).
/// The system ends every Live Activity after about 8 hours; it starts again the next time
/// the app is opened while the phones are linked.
final class LiveActivityManager {
    private var activity: Activity<TwinLineAttributes>?
    /// Alerts are only worth interrupting for; the island itself is updated far more often.
    private var lastAlert: (title: String, body: String)?

    func sync(
        _ state: TwinLineAttributes.ContentState,
        enabled: Bool,
        canStart: Bool,
        alert: (title: String, body: String)? = nil
    ) {
        guard enabled, ActivityAuthorizationInfo().areActivitiesEnabled else {
            end()
            return
        }

        if activity == nil {
            activity = Activity<TwinLineAttributes>.activities.first(where: { $0.activityState == .active })
        }

        if let current = activity, current.activityState == .active {
            // A code or a call is what the user should see first: keep the island a little longer.
            let stale = Date().addingTimeInterval(state.code != nil ? 600 : 900)
            let content = ActivityContent(state: state, staleDate: stale)
            lastAlert = alert
            Task {
                if let alert {
                    let configuration = AlertConfiguration(
                        title: LocalizedStringResource(stringLiteral: alert.title),
                        body: LocalizedStringResource(stringLiteral: alert.body),
                        sound: .default
                    )
                    await current.update(content, alertConfiguration: configuration)
                } else {
                    await current.update(content)
                }
            }
            return
        }

        activity = nil
        guard canStart else { return }
        do {
            activity = try Activity<TwinLineAttributes>.request(
                attributes: TwinLineAttributes(name: "TwinLine"),
                content: ActivityContent(state: state, staleDate: nil),
                pushType: nil
            )
        } catch {
            // The widget extension is missing (lite build), the user turned Live Activities
            // off in iOS Settings, or the system limit was reached. Nothing to do.
        }
    }

    func end() {
        activity = nil
        lastAlert = nil
        Task {
            for running in Activity<TwinLineAttributes>.activities {
                await running.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
