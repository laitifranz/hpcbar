import SwiftUI

/// Heads a settings pane when the settings could not be saved. Nothing is shown without an error.
struct SaveErrorSection: View {
    let error: String?

    var body: some View {
        if let error {
            Section {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }
        }
    }
}
