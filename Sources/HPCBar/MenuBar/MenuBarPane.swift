import HPCBarCore
import SwiftUI

struct MenuBarPane: View {
    @Bindable var store: StatusStore

    private var menuBar: Binding<MenuBarPreferences> { $store.preferences.menuBar }

    var body: some View {
        let preferences = store.preferences.menuBar
        Form {
            SaveErrorSection(error: store.preferencesError)

            Section {
                LabeledContent("Preview") {
                    MenuBarPreview(content: MenuBarContent(store: store))
                }
            }

            Section("Icon") {
                Picker("Show", selection: menuBar.style) {
                    Text("One icon for all clusters").tag(MenuBarPreferences.Style.icon)
                    Text("One icon that changes shape").tag(MenuBarPreferences.Style.symbols)
                    Text("One dot per cluster").tag(MenuBarPreferences.Style.dots)
                }
                Toggle(isOn: menuBar.colored) {
                    Text("Show status with color")
                    Text(
                        "Green operational, blue maintenance, yellow degraded, orange major incident, red unavailable. \(colorOffNote(for: preferences.style))"
                    )
                }
            }

            Section {
                Picker("Beside the icon", selection: menuBar.text) {
                    Text("Nothing").tag(MenuBarPreferences.Text.none)
                    Text("Clusters with a problem").tag(MenuBarPreferences.Text.problems)
                    Text("Certificate time left").tag(MenuBarPreferences.Text.certificate)
                    Text("Job counts").tag(MenuBarPreferences.Text.jobs)
                    Text("Custom").tag(MenuBarPreferences.Text.custom)
                }
                if preferences.text == .custom {
                    TextField("Template", text: menuBar.template, prompt: Text(MenuBarPreferences.defaultTemplate))
                        .font(.body.monospaced())
                }
            } header: {
                Text("Text")
            } footer: {
                Text(note(for: preferences.text))
                    .sectionFooter()
            }
        }
        .formStyle(.grouped)
    }

    private func colorOffNote(for style: MenuBarPreferences.Style) -> String {
        switch style {
        case .icon: String(localized: "When off, the icon stays plain and does not show status.")
        case .symbols:
            String(
                localized:
                    "When off, only the shape shows status: a cross for unavailable, a triangle for an incident, a wrench for maintenance."
            )
        case .dots: String(localized: "When off, filled dots mark the clusters with a problem.")
        }
    }

    /// "{status} for overall status, {problems} for clusters with a problem, …"
    private var tokenList: String {
        MenuBarText.tokens.map { String(localized: "{\($0.name)} for \($0.meaning)") }
            .joined(separator: ", ")
    }

    private func note(for text: MenuBarPreferences.Text) -> String {
        switch text {
        case .none: String(localized: "Only the icon is shown.")
        case .problems:
            String(
                localized: "The number of clusters that are degraded or worse. Nothing is shown while all are fine.")
        case .certificate:
            String(
                localized: "Time until the first SSH certificate expires. Nothing is shown without a certificate.")
        case .jobs:
            String(
                localized:
                    "Running (R) and queued (PD) jobs across all clusters, from the last time the menu was opened. Jobs are never checked in the background, so the counts are dimmed once they are out of date."
            )
        case .custom:
            String(
                localized:
                    "Use \(tokenList). Cut off after \(MenuBarPreferences.maxTextLength) characters."
            )
        }
    }
}
