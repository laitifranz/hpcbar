import AppKit
import HPCBarCore
import SwiftUI

struct ClusterEditor: View {
    let store: StatusStore
    let original: Cluster?
    /// Reads the aliases to offer for the SSH host. Replaced in snapshots, which must not
    /// depend on the files of the Mac they are made on.
    var loadHosts: @Sendable () -> [String] = { SSHConfig.userHosts() }
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ClusterDraft
    /// The aliases of `~/.ssh/config`, offered for the SSH host. Empty until read, and when
    /// there are none: then the field stands alone.
    @State private var knownHosts: [String] = []

    init(store: StatusStore, original: Cluster?, loadHosts: (@Sendable () -> [String])? = nil) {
        self.store = store
        self.original = original
        if let loadHosts { self.loadHosts = loadHosts }
        _draft = State(initialValue: ClusterDraft(editing: original))
    }

    private var problem: String? {
        store.validationError(for: draft.cluster, replacing: original?.name)
    }

    private var siteNote: String {
        store.catalog.site(draft.site).map { String(localized: "Provides: \($0.format.summary).") }
            ?? String(localized: "No status page; only your jobs and certificate. Give it an SSH host below.")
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
                        .sectionFooter()
                }

                if let site = store.catalog.site(draft.site) {
                    Section {
                        TextField(
                            "Match", text: $draft.match,
                            prompt: draft.name.isEmpty ? Text("Same as name") : Text(verbatim: draft.name))
                    } footer: {
                        Text("Comma-separated, case-insensitive. \(site.matchHint)")
                            .sectionFooter()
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
                    .sectionFooter()
                }

                Section {
                    if knownHosts.isEmpty {
                        TextField("SSH host", text: $draft.sshHost, prompt: Text("Optional alias from ~/.ssh/config"))
                    } else {
                        LabeledContent("SSH host") {
                            HStack {
                                TextField("SSH host", text: $draft.sshHost, prompt: Text("Optional alias"))
                                    .labelsHidden()
                                Menu("Choose…") {
                                    ForEach(knownHosts, id: \.self) { host in
                                        Button(host) { draft.sshHost = host }
                                    }
                                }
                                .fixedSize()
                                .help("Hosts from ~/.ssh/config")
                            }
                        }
                    }
                } header: {
                    Text("Jobs")
                } footer: {
                    Text(
                        "With a host, HPCBar runs squeue for your user there, only when you open the menu or press refresh. How often, and how fresh the certificate must be, is set in Settings → Jobs."
                    )
                    .sectionFooter()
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
                Button(original == nil ? String(localized: "Add") : String(localized: "Save"), action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(problem != nil)
            }
            .padding(Metrics.barPadding)
        }
        .frame(width: Metrics.sheetWidth, height: 640)
        .task {
            // Read once per sheet, off the main actor: it is a few small files on this Mac.
            knownHosts = await Task.detached(operation: loadHosts).value
        }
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
        panel.message = String(localized: "Choose an SSH certificate (a file ending in -cert.pub)")
        if panel.runModal() == .OK, let url = panel.url {
            draft.setCertificate(file: url)
        }
    }
}
