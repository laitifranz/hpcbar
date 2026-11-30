import AppKit
import HPCBarCore
import SwiftUI

struct ClusterEditor: View {
    let store: StatusStore
    let original: Cluster?
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ClusterDraft

    init(store: StatusStore, original: Cluster?) {
        self.store = store
        self.original = original
        _draft = State(initialValue: ClusterDraft(editing: original, catalog: store.catalog))
    }

    private var problem: String? {
        store.validationError(for: draft.cluster, replacing: original?.name)
    }

    private var siteNote: String {
        store.catalog.site(draft.site).map { "Provides: \($0.format.summary)." }
            ?? "No status page; only your jobs and certificate. Give it an SSH host below."
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $draft.name, prompt: Text("JUWELS"))
                    Picker("Site", selection: $draft.site) {
                        ForEach(store.catalog.sites) { site in
                            Text(site.name).tag(String?.some(site.id))
                        }
                        Divider()
                        Text("None (jobs only)").tag(String?.none)
                    }
                    .onChange(of: draft.site) { old, _ in
                        draft.followStatusPage(from: old, in: store.catalog)
                    }
                } footer: {
                    Text(siteNote)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let site = store.catalog.site(draft.site) {
                    Section {
                        TextField(
                            "Match", text: $draft.match, prompt: Text(draft.name.isEmpty ? "Same as name" : draft.name))
                    } footer: {
                        Text("Comma-separated, case-insensitive. \(site.matchHint)")
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                Section {
                    Toggle("Show in menu", isOn: $draft.isEnabled)
                }

                Section {
                    TextField("Status page", text: $draft.statusPage, prompt: Text("https://…"))
                    LabeledContent("SSH certificate") {
                        HStack {
                            TextField("SSH certificate", text: $draft.certificate, prompt: Text("Optional"))
                                .labelsHidden()
                            Button("Choose…", action: chooseCertificate)
                        }
                    }
                } footer: {
                    Text(
                        "A -cert.pub file, or agent: followed by text that identifies a certificate in the SSH agent (agent: alone means any). Its expiry is read on this Mac; nothing is sent anywhere."
                    )
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Section {
                    TextField("SSH host", text: $draft.sshHost, prompt: Text("Optional alias from ~/.ssh/config"))
                } header: {
                    Text("Jobs")
                } footer: {
                    Text(
                        "With a host, HPCBar runs squeue for your user there, only when you open the menu or press refresh. How often, and how fresh the certificate must be, is set in Settings → Jobs."
                    )
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                if let problem, !draft.name.isEmpty {
                    Text(problem).font(.caption).foregroundStyle(.red)
                }
                Spacer()
                Button("Cancel", role: .cancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button(original == nil ? "Add" : "Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(problem != nil)
            }
            .padding(Metrics.barPadding)
        }
        .frame(width: Metrics.sheetWidth, height: 640)
    }

    private func cancel() {
        dismiss()
    }

    private func save() {
        let cluster = draft.cluster
        Task { await store.saveCluster(cluster, replacing: original?.name) }
        dismiss()
    }

    private func chooseCertificate() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL.homeDirectory.appending(path: ".ssh")
        panel.showsHiddenFiles = true
        panel.allowsMultipleSelection = false
        panel.message = "Choose an SSH certificate (a file ending in -cert.pub)"
        if panel.runModal() == .OK, let url = panel.url {
            draft.setCertificate(file: url)
        }
    }
}
