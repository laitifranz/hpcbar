import SwiftUI

/// A problem to tell the user about, in red behind a warning sign. The caller sets the font.
struct ErrorLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.red)
    }
}
