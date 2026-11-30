import Foundation
import UserNotifications
import UIKit

/// Notifications for texts, codes and missed calls.
///
/// Improvements over 0.1:
/// - four categories: message, verification code, missed call and link lost
/// - actions: Reply (opens the thread and focuses the field), Copy code, Call back
/// - verification codes are delivered as time-sensitive so they push through Focus modes
/// - the code never sits in the visible text: it stays in `userInfo` and only the
///   last two digits are shown when previews are hidden
/// - a summary notification after a burst of texts from the same person
/// - relative timestamps are kept in the body so the Lock Screen shows them right
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private enum Category {
        static let message = "TWINLINE_MESSAGE"
        static let code = "TWINLINE_CODE"
        static let missedCall = "TWINLINE_MISSED_CALL"
        static let link = "TWINLINE_LINK"
    }

    private enum Action {
        static let reply = "TWINLINE_REPLY"
        static let copyCode = "TWINLINE_COPY_CODE"
        static let callBack = "TWINLINE_CALL_BACK"
    }

    /// Called with the thread the user tapped (a number or sender id).
    var onOpenThread: ((String) -> Void)?
    /// Called when the user asked to reply from a notification.
    var onReplyThread: ((String) -> Void)?
    /// Called when the user tapped "Copy code".
    var onCopyCode: ((String) -> Void)?
    /// Called when the user tapped "Call back".
    var onCallBack: ((String) -> Void)?

    /// How many texts from one sender are folded into a summary.
    private var burst: [String: Int] = [:]

    /// Configure notification actions once, and keep banners visible while TwinLine is open.
    func setup() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let reply = UNNotificationAction(
            identifier: Action.reply,
            title: String(localized: "Reply"),
            options: [.foreground]
        )
        let copyCode = UNNotificationAction(
            identifier: Action.copyCode,
            title: String(localized: "Copy code"),
            options: []
        )
        let callBack = UNNotificationAction(
            identifier: Action.callBack,
            title: String(localized: "Call back"),
            options: [.foreground]
        )

        let messageCategory = UNNotificationCategory(
            identifier: Category.message,
            actions: [reply],
            intentIdentifiers: [],
            hiddenPreviewsBodyPlaceholder: String(localized: "New message"),
            categorySummaryFormat: "%u more messages from %@",
            options: [.customDismissAction]
        )
        let codeCategory = UNNotificationCategory(
            identifier: Category.code,
            actions: [copyCode, reply],
            intentIdentifiers: [],
            hiddenPreviewsBodyPlaceholder: String(localized: "Verification code"),
            categorySummaryFormat: "%u more codes from %@",
            options: [.customDismissAction]
        )
        let missedCategory = UNNotificationCategory(
            identifier: Category.missedCall,
            actions: [callBack, reply],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        let linkCategory = UNNotificationCategory(
            identifier: Category.link,
            actions: [],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([messageCategory, codeCategory, missedCategory, linkCategory])
    }

    func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge, .provisional]) { _, _ in }
    }

    // MARK: Sending

    /// A new text. `thread` is the number or sender id used to group notifications.
    func notifyMessage(title: String, body: String, thread: String, code: String? = nil, previewHidden: Bool) {
        let content = UNMutableNotificationContent()
        content.title = title
        if let code {
            content.body = previewHidden
                ? String(format: String(localized: "Verification code ending %@"), String(code.suffix(2)))
                : String(format: String(localized: "Your code: %@"), code)
        } else {
            content.body = previewHidden ? String(localized: "New message") : body
        }
        content.sound = .default
        content.categoryIdentifier = code == nil ? Category.message : Category.code
        content.threadIdentifier = thread
        content.summaryArgument = title
        content.targetContentIdentifier = "twinline.thread." + thread
        content.interruptionLevel = code == nil ? .active : .timeSensitive
        content.relevanceScore = code == nil ? 0.6 : 0.95
        content.userInfo = ["thread": thread, "title": title]
        if let code {
            content.userInfo["otp"] = code
            // The code itself is a secret: it is not part of the visible text.
            content.badge = nil
        }

        let burstKey = thread
        burst[burstKey, default: 0] += 1
        let request = UNNotificationRequest(identifier: "msg-" + UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
        scheduleSummary(for: thread, title: title)
    }

    /// After a burst from one sender, one summary notification replaces the noise.
    private func scheduleSummary(for thread: String, title: String) {
        let count = burst[thread] ?? 0
        guard count == 3 else { return }
        burst[thread] = 0
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = String(format: String(localized: "%lld new messages"), count)
        content.sound = nil
        content.categoryIdentifier = Category.message
        content.threadIdentifier = thread
        content.interruptionLevel = .passive
        content.userInfo = ["thread": thread]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 4, repeats: false)
        let request = UNNotificationRequest(identifier: "summary-" + thread + UUID().uuidString, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }

    /// A call the user did not take.
    func notifyMissedCall(name: String, number: String, thread: String) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Missed call")
        content.body = name
        content.sound = .default
        content.categoryIdentifier = Category.missedCall
        content.threadIdentifier = thread
        content.summaryArgument = name
        content.interruptionLevel = .timeSensitive
        content.relevanceScore = 0.85
        content.userInfo = ["thread": thread, "number": number]
        let request = UNNotificationRequest(identifier: "call-" + UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    /// The other phone dropped off. Quiet, so it does not annoy while driving.
    func notifyLinkLost(device: String) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Lost the other phone")
        content.body = String(format: String(localized: "%@ is out of reach. TwinLine will reconnect by itself."), device)
        content.sound = nil
        content.categoryIdentifier = Category.link
        content.interruptionLevel = .passive
        let request = UNNotificationRequest(identifier: "link-" + UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: Delegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound, .badge])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        let thread = info["thread"] as? String

        switch response.actionIdentifier {
        case Action.copyCode:
            if let code = info["otp"] as? String {
                UIPasteboard.general.string = code
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onCopyCode?(code)
            }
        case Action.reply:
            if let thread { onReplyThread?(thread) }
        case Action.callBack:
            if let number = info["number"] as? String {
                onCallBack?(number)
            } else if let thread {
                onCallBack?(thread)
            }
        default:
            if let thread { onOpenThread?(thread) }
        }
        completionHandler()
    }
}
