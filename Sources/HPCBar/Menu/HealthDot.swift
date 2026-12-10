import HPCBarCore
import SwiftUI

/// A coloured dot for a health. It always sits beside the health in words.
struct HealthDot: View {
    let health: Health?
    /// An outdated health is drawn as a ring, so it differs by shape and not only by colour.
    var isOutdated = false

    private static let size: Double = 10

    var body: some View {
        Circle()
            // A border of half the size fills the dot.
            .strokeBorder(color, lineWidth: isOutdated ? 2 : Self.size / 2)
            .frame(width: Self.size, height: Self.size)
            .accessibilityLabel(label)
    }

    private var label: String {
        let health = health?.label ?? String(localized: "No health information")
        return isOutdated ? String(localized: "\(health), out of date") : health
    }

    private var color: Color {
        switch health {
        case .ok: .green
        case .degraded: .yellow
        case .major: .orange
        case .down: .red
        case nil: .gray.opacity(0.5)
        }
    }
}
