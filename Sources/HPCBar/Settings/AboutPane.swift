import AppKit
import HPCBarCore
import SwiftUI

struct AboutPane: View {
    let store: StatusStore

    private var version: String {
        let info = Bundle.main.infoDictionary
        guard let short = info?["CFBundleShortVersionString"] as? String else {
            return String(localized: "Development build")
        }
        let build = info?["CFBundleVersion"] as? String
        return build.map { String(localized: "Version \(short) (\($0))") } ?? String(localized: "Version \(short)")
    }

    var body: some View {
        VStack(spacing: 14) {
            AppIcon()
                .accessibilityHidden(true)
                .padding(.top, 12)

            VStack(spacing: 4) {
                Text("HPCBar").font(.title2.bold())
                Text(version).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }

            Text("The status of your HPC clusters, in the menu bar.")
                .multilineTextAlignment(.center)
            Text("Made with ❤️ by [@laitifranz](https://francescolaiti.com)")
                .font(.callout)
                .foregroundStyle(.secondary)

            Form {
                Section {
                    Text(
                        "HPCBar reads the public status pages of the sites below, and only of those whose clusters are in your list. It connects to a cluster only if you give it an SSH host, and then only to list your own jobs. Nothing about you or your Mac is sent anywhere else."
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    Button("Show Data Folder in Finder", action: showDataFolder)
                } header: {
                    Text("Privacy")
                }
                Section("Supported sites") {
                    ForEach(store.catalog.groups) { group in
                        if let site = group.sites.first {
                            LabeledContent {
                                Link(
                                    site.statusPage.host() ?? site.statusPage.absoluteString,
                                    destination: site.statusPage)
                            } label: {
                                Text(group.name)
                                Text(site.format.summary)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
    }

    private func showDataFolder() {
        NSWorkspace.shared.activateFileViewerSelecting([store.storage.directory])
    }
}
