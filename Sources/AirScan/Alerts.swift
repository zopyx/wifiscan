import Foundation
import UserNotifications
import AirScanCore

/// Posts channel-change and strong-neighbour alerts as macOS notifications.
/// Nothing is scheduled unless the user turned alerts on in Preferences.
@MainActor
enum AlertCenter {
    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private static var lastPosted: [String: Date] = [:]

    static func post(_ alerts: [ChannelAlert]) {
        let now = Date()
        guard AppSettings.shared.alertsEnabled, !alerts.isEmpty else { return }
        for alert in alerts {
            let key = alert.title + "|" + alert.body
            if let last = lastPosted[key], now.timeIntervalSince(last) < 600 { continue }
            lastPosted[key] = now
            let content = UNMutableNotificationContent()
            content.title = t(alert.title)
            content.body = t(alert.body)
            content.sound = .default
            let request = UNNotificationRequest(identifier: UUID().uuidString,
                                                content: content, trigger: nil)
            UNUserNotificationCenter.current().add(request)
        }
    }
}
