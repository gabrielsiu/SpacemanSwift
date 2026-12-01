import Foundation
import UserNotifications

/// Persists the daily-reminder preferences and keeps the scheduled local notification in sync.
@MainActor
@Observable
final class NotificationSettings {
    private enum Key {
        static let enabled = "notifications.enabled"
        static let hour = "notifications.hour"
        static let minute = "notifications.minute"
    }

    private static let requestID = "daily-strip-reminder"

    private let defaults: UserDefaults
    private let center = UNUserNotificationCenter.current()

    /// Whether the user has turned reminders on (and the system allows them).
    private(set) var isEnabled: Bool
    /// True when the system-level permission has been denied, so the toggle can't work.
    private(set) var permissionDenied = false

    /// Time of day for the reminder. Defaults to 8:00 AM.
    var time: Date {
        didSet {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
            defaults.set(parts.hour ?? 8, forKey: Key.hour)
            defaults.set(parts.minute ?? 0, forKey: Key.minute)
            if isEnabled { schedule() }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isEnabled = defaults.bool(forKey: Key.enabled)
        let hour = defaults.object(forKey: Key.hour) as? Int ?? 8
        let minute = defaults.object(forKey: Key.minute) as? Int ?? 0
        time = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now
    }

    /// Reconcile with the system permission (the user may have changed it in Settings.app).
    func refresh() async {
        let status = await center.notificationSettings().authorizationStatus
        permissionDenied = status == .denied
        if permissionDenied && isEnabled {
            setEnabledFlag(false)
            center.removePendingNotificationRequests(withIdentifiers: [Self.requestID])
        }
    }

    func setEnabled(_ enabled: Bool) async {
        guard enabled else {
            setEnabledFlag(false)
            center.removePendingNotificationRequests(withIdentifiers: [Self.requestID])
            return
        }
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        permissionDenied = !granted
        setEnabledFlag(granted)
        if granted { schedule() }
    }

    private func setEnabledFlag(_ value: Bool) {
        isEnabled = value
        defaults.set(value, forKey: Key.enabled)
    }

    private func schedule() {
        let content = UNMutableNotificationContent()
        content.title = "Today's Strip"
        content.body = "Your daily Calvin and Hobbes strip is ready to read."
        content.sound = .default

        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: true)
        let request = UNNotificationRequest(identifier: Self.requestID, content: content, trigger: trigger)
        center.add(request) // same identifier replaces any existing request
    }
}
