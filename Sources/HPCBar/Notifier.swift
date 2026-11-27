import Foundation
import HPCBarCore
import UserNotifications

/// Delivers the events `StatusDiff` produces, subject to the user's preferences.
@MainActor
final class Notifier {
    enum Permission {
        case allowed, denied, notAsked
        /// `swift run` has no app bundle, and notifications need one.
        case unavailable
    }

    private let available: Bool
    private var warnedCertificates: Set<String> = []

    init(available: Bool = Bundle.main.bundleIdentifier != nil) {
        self.available = available
    }

    func permission() async -> Permission {
        guard available else { return .unavailable }
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .denied: return .denied
        case .notDetermined: return .notAsked
        default: return .allowed
        }
    }

    /// Shows the system permission prompt the first time it is called.
    func requestPermission() async {
        guard available else { return }
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    func deliver(_ events: [NotificationEvent], preferences: NotificationPreferences) {
        for event in events where preferences.allows(event) {
            post(title: event.title, body: event.body)
        }
    }

    /// Warns once per certificate; the warning re-arms after the certificate is renewed.
    func certificatesChecked(
        _ certificates: [String: CertificateValidity], now: Date, preferences: NotificationPreferences
    ) {
        let leadTime = TimeInterval(preferences.certificateLeadMinutes) * 60
        for (name, validity) in certificates {
            let event = StatusDiff.certificateEvent(cluster: name, validity: validity, now: now, leadTime: leadTime)
            if let event {
                if warnedCertificates.insert(name).inserted { deliver([event], preferences: preferences) }
            } else if case .until(let expiry) = validity, expiry > now {
                warnedCertificates.remove(name)
            }
        }
    }

    func sendTest() {
        post(title: "HPCBar test notification", body: "Notifications are working.")
    }

    private func post(title: String, body: String) {
        guard available else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }
}
