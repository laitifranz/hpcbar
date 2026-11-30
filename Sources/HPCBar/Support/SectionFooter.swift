import SwiftUI

extension View {
    /// For the note under a section of a grouped form: leading-aligned over the full width,
    /// also when the text wraps.
    func sectionFooter() -> some View {
        multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
