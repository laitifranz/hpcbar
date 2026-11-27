import Foundation
import HPCBarCore
import UserNotifications

/// Posts a notification when something changed between two refreshes.
@MainActor
final class Notifier {
    /// Notifications need a real app bundle; `swift run` has none.
    private let enabled = Bundle.main.bundleIdentifier != nil
    private var warnedCertificates: Set<String> = []
    private let certificateWarning: TimeInterval = 3600

    init() {
        guard enabled else { return }
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
    }

    func statusChanged(for cluster: Cluster, from old: ClusterStatus?, to new: ClusterStatus) {
        // No previous status means first launch: stay quiet.
        guard let old else { return }

        let before = old.health ?? .ok
        if let after = new.health, after > before {
            let affected = new.services.filter { $0.health > .ok }.map(\.name).joined(separator: ", ")
            post(title: "\(cluster.name): \(after.label)", body: affected)
        } else if before > .ok, new.health == .ok {
            post(title: "\(cluster.name) is operational again", body: "")
        }

        let knownMaintenances = Set(old.maintenances.map(\.id))
        for maintenance in new.maintenances where !knownMaintenances.contains(maintenance.id) {
            post(
                title: "\(cluster.name): maintenance scheduled",
                body: "\(maintenance.title) — \(maintenance.start.formatted(date: .abbreviated, time: .shortened))"
            )
        }

        let knownNews = Set(old.news.map(\.id))
        for item in new.news where !knownNews.contains(item.id) {
            post(title: "\(cluster.name): \(item.title)", body: item.body)
        }
    }

    func certificatesChecked(_ certificates: [String: CertificateValidity], now: Date) {
        for (name, validity) in certificates {
            guard case .until(let expiry) = validity else { continue }
            let remaining = expiry.timeIntervalSince(now)
            if remaining > certificateWarning {
                warnedCertificates.remove(name)  // renewed
            } else if remaining > 0, warnedCertificates.insert(name).inserted {
                post(
                    title: "\(name): SSH certificate expires soon",
                    body: "Valid until \(expiry.formatted(date: .omitted, time: .shortened))."
                )
            }
        }
    }

    private func post(title: String, body: String) {
        guard enabled else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }
}
