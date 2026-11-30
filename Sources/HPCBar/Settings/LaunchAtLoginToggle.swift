import SwiftUI

/// The "Launch at login" switch with its note, as rows of a form. Used by the General pane and
/// the welcome window, which both show the system registration as it is.
struct LaunchAtLoginToggle: View {
    @State private var isOn = LoginItem.isEnabled
    @State private var error: String?

    var body: some View {
        Toggle("Launch at login", isOn: $isOn)
            .disabled(!LoginItem.isAvailable)
            .onChange(of: isOn) { _, enabled in
                setEnabled(enabled)
            }
        if !LoginItem.isAvailable {
            Text("Available when HPCBar runs as an app bundle.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if let error {
            Text(error).font(.caption).foregroundStyle(.red)
        }
    }

    /// Registers or unregisters the login item, and puts the switch back when that fails.
    private func setEnabled(_ enabled: Bool) {
        guard enabled != LoginItem.isEnabled else { return }
        do {
            try LoginItem.setEnabled(enabled)
            error = nil
        } catch {
            self.error = error.localizedDescription
            isOn = LoginItem.isEnabled
        }
    }
}
