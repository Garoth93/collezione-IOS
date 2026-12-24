import UIKit
import UserNotifications
import CollezioneCore

/// Tactile feedback.
@MainActor
enum Haptics {
    static func tick() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func light() { UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.6) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func selection() { UISelectionFeedbackGenerator().selectionChanged() }
}

/// Keeps the app alive a few seconds while saving in the background.
@MainActor
enum BackgroundWork {
    private final class Token {
        var id: UIBackgroundTaskIdentifier = .invalid
    }

    static func run(_ name: String, _ work: @escaping @MainActor () async -> Void) {
        let token = Token()
        token.id = UIApplication.shared.beginBackgroundTask(withName: name) {
            UIApplication.shared.endBackgroundTask(token.id)
            token.id = .invalid
        }
        Task { @MainActor in
            await work()
            if token.id != .invalid {
                UIApplication.shared.endBackgroundTask(token.id)
                token.id = .invalid
            }
        }
    }
}

/// Local notifications for loans and warranties: always rebuilt from the data.
enum Reminders {
    static func sync(_ data: CollectionData) {
        let plans = ReminderPlan.plans(data)
        Task.detached(priority: .utility) {
            let center = UNUserNotificationCenter.current()
            let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("collezione.") }
            let new = Set(plans.map(\.id))
            center.removePendingNotificationRequests(withIdentifiers: old.filter { !new.contains($0) })
            for p in plans {
                let c = UNMutableNotificationContent()
                c.title = p.title
                c.body = p.body
                c.sound = .default
                c.userInfo = ["item": p.itemID.uuidString]
                let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: p.date)
                try? await center.add(UNNotificationRequest(identifier: p.id, content: c, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
            }
        }
    }

    /// Asked only when the user sets the first reminder.
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }
}

/// Shows reminders also with the app open; a tap opens the piece.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let s = response.notification.request.content.userInfo["item"] as? String, let id = UUID(uuidString: s) else { return }
        await MainActor.run { AppModel.shared.open(item: id) }
    }
}
