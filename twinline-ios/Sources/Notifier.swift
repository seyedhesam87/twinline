import Foundation
import UserNotifications
import UIKit

final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private enum Category {
        static let message = "TWINLINE_MESSAGE"
        static let code = "TWINLINE_CODE"
        static let copyCode = "TWINLINE_COPY_CODE"
    }

    /// Configure notification actions once, and keep banners visible while TwinLine is open.
    func setup() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let copyCode = UNNotificationAction(
            identifier: Category.copyCode,
            title: String(localized: "Copy code"),
            options: []
        )
        let messageCategory = UNNotificationCategory(
            identifier: Category.message,
            actions: [],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        let codeCategory = UNNotificationCategory(
            identifier: Category.code,
            actions: [copyCode],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        center.setNotificationCategories([messageCategory, codeCategory])
    }

    func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func notify(title: String, body: String, code: String? = nil) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = code == nil ? Category.message : Category.code
        // Messages from one sender are stacked together by iOS.
        content.threadIdentifier = Self.threadKey(title)
        content.summaryArgument = title
        content.summaryArgumentCount = 1
        content.targetContentIdentifier = "twinline.messages"
        content.interruptionLevel = .active
        content.relevanceScore = code == nil ? 0.65 : 0.95
        if let code {
            content.userInfo["otp"] = code
            content.userInfo["sender"] = title
        }
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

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
        if response.actionIdentifier == Category.copyCode,
           let code = response.notification.request.content.userInfo["otp"] as? String {
            UIPasteboard.general.string = code
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        completionHandler()
    }

    private static func threadKey(_ value: String) -> String {
        let normalized = value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let safe = normalized.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(String.UnicodeScalarView(safe).prefix(48))
    }
}
