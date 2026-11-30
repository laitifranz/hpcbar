import HPCBarCore
import SwiftUI

/// A coloured dot for a health. It always sits beside the health in words.
struct HealthDot: View {
    let health: Health?

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 10, height: 10)
            .accessibilityLabel(health?.label ?? "No health information")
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
