/// Sizes shared by more than one view, so the menu, the settings and the sheets stay in step.
enum Metrics {
    static let menuWidth: Double = 340
    static let paneWidth: Double = 520
    static let sheetWidth: Double = 460
    /// Around the content of the menu.
    static let menuPadding: Double = 14
    /// Between the cards of the menu, and between the controls of its footer.
    static let menuSpacing: Double = 12
    /// Inside a card or banner of the menu, and around the bar under the cluster list.
    static let cardPadding: Double = 10
    static let cardCornerRadius: Double = 8
    /// Around the search field and the button bar of a sheet.
    static let barPadding: Double = 12
    /// Lines up a job with the text of the label above it.
    static let jobIndent: Double = 26
}
