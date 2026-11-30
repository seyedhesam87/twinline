import Foundation
import UIKit
import UserNotifications

/// Notifications with actions: reply right from the banner, copy a code, mark as read, call back.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let replyAction = "twinline.reply"
    static let readAction = "twinline.read"
    static let copyAction = "twinline.copy"
    static let callAction = "twinline.call"

    /// (address, text)
    var onReply: ((String, String) -> Void)?
    var onRead: ((String) -> Void)?
    var onCall: ((String) -> Void)?
    var onOpen: ((String) -> Void)?

    /// Call early so notifications are also shown while the app is open.
    func setup() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let reply = UNTextInputNotificationAction(
            identifier: Self.replyAction,
            title: String(localized: "Reply"),
            options: [],
            icon: UNNotificationActionIcon(systemImageName: "arrowshape.turn.up.left.fill"),
            textInputButtonTitle: String(localized: "Send"),
            textInputPlaceholder: String(localized: "Message")
        )
        let read = UNNotificationAction(
            identifier: Self.readAction,
            title: String(localized: "Mark as read"),
            options: [],
            icon: UNNotificationActionIcon(systemImageName: "checkmark.circle.fill")
        )
        let copy = UNNotificationAction(
            identifier: Self.copyAction,
            title: String(localized: "Copy code"),
            options: [.foreground],
            icon: UNNotificationActionIcon(systemImageName: "doc.on.doc.fill")
        )
        let call = UNNotificationAction(
            identifier: Self.callAction,
            title: String(localized: "Call back"),
            options: [.foreground],
            icon: UNNotificationActionIcon(systemImageName: "phone.fill")
        )
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "sms", actions: [reply, read], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: "smsCode", actions: [copy, reply, read], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: "missed", actions: [call], intentIdentifiers: [], options: []),
        ])
    }

    func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func setBadge(_ count: Int) {
        UNUserNotificationCenter.current().setBadgeCount(count)
    }

    func clear(thread: String) {
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { items in
            let ids = items.filter { $0.request.content.threadIdentifier == thread }.map(\.request.identifier)
            center.removeDeliveredNotifications(withIdentifiers: ids)
        }
    }

    func notify(
        title: String,
        body: String,
        category: String? = nil,
        thread: String? = nil,
        info: [String: String] = [:],
        sound: Bool = true,
        badge: Int? = nil,
        urgent: Bool = false
    ) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if sound { content.sound = .default }
        if let category { content.categoryIdentifier = category }
        if let thread { content.threadIdentifier = thread }
        if let badge { content.badge = NSNumber(value: badge) }
        if urgent { content.interruptionLevel = .timeSensitive }
        content.userInfo = info
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        let addr = (info["addr"] as? String) ?? ""
        let code = info["code"] as? String
        DispatchQueue.main.async {
            switch response.actionIdentifier {
            case Self.replyAction:
                if let text = (response as? UNTextInputNotificationResponse)?.userText, !addr.isEmpty {
                    self.onReply?(addr, text)
                }
            case Self.readAction:
                self.onRead?(addr)
            case Self.copyAction:
                if let code { UIPasteboard.general.string = code }
                self.onRead?(addr)
            case Self.callAction:
                self.onCall?(addr)
            case UNNotificationDefaultActionIdentifier:
                if !addr.isEmpty { self.onOpen?(addr) }
            default:
                break
            }
            completionHandler()
        }
    }
}
