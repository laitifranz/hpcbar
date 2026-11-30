import AppKit
import HPCBarCore
import ServiceManagement
import SwiftUI

// MARK: - General

struct GeneralPane: View {
    @Bindable var store: StatusStore
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var loginError: String?

    private var isPaused: Binding<Bool> {
        Binding {
            store.isPaused
        } set: { paused in
            if paused {
                store.pause(until: nil)
            } else {
                Task { await store.resume() }
            }
        }
    }

    var body: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .disabled(!LoginItem.isAvailable)
                    .onChange(of: launchAtLogin) { _, enabled in
                        guard enabled != LoginItem.isEnabled else { return }
                        do {
                            try LoginItem.setEnabled(enabled)
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                            launchAtLogin = LoginItem.isEnabled
                        }
                    }
                if !LoginItem.isAvailable {
                    Text("Available when HPCBar runs as an app bundle.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }

            Section {
                Picker("Check status every", selection: $store.preferences.refreshMinutes) {
                    ForEach(Preferences.refreshChoices, id: \.self) { minutes in
                        Text(minutes < 60 ? "\(minutes) minutes" : "1 hour").tag(minutes)
                    }
                }
                Picker(selection: $store.preferences.manualRefreshSeconds) {
                    ForEach(Preferences.manualRefreshChoices, id: \.self) { seconds in
                        Text(duration(seconds: seconds)).tag(seconds)
                    }
                } label: {
                    Text("Refresh button, at most every")
                    Text("Applies to status feeds and to login nodes")
                }
                Toggle(isOn: isPaused) {
                    Text("Pause updates")
                    Text("No status feed or login node is contacted while paused")
                }
            } header: {
                Text("Updates")
            } footer: {
                Text(
                    "Each status feed is requested once per interval, however many clusters use it. After an error HPCBar waits longer before trying again, up to 2 hours."
                )
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section("Menu") {
                Toggle(isOn: $store.preferences.showServices) {
                    Text("List each part of a cluster")
                    Text(
                        "For example JUPITER Booster and JUPITER Cluster on separate rows. When off, a cluster shows only its worst status."
                    )
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Thin wrapper over the system "open at login" registration.
enum LoginItem {
    static var isAvailable: Bool { Bundle.main.bundleIdentifier != nil }
    static var isEnabled: Bool { isAvailable && SMAppService.mainApp.status == .enabled }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}

// MARK: - Clusters

struct ClustersPane: View {
    let store: StatusStore
    @State private var selection: String?
    @State private var editing: EditorTarget?
    @State private var isBrowsing = false
    /// Set when the browser was left for the editor, which opens once the browser has closed.
    @State private var wantsCustomCluster = false

    /// What the editor sheet is working on.
    struct EditorTarget: Identifiable {
        var original: Cluster?
        var id: String { original?.name ?? "" }
    }

    private func subtitle(of cluster: Cluster) -> String {
        if let site = store.site(for: cluster) {
            return ([site.name] + (cluster.match.isEmpty ? [] : [cluster.match.joined(separator: ", ")]))
                .joined(separator: " · ")
        }
        if let unknown = cluster.site { return "Unknown site “\(unknown)”" }
        return "Jobs only · \(cluster.sshHost ?? "no SSH host")"
    }

    var body: some View {
        VStack(spacing: 0) {
            List(selection: $selection) {
                ForEach(store.clusters) { cluster in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cluster.name)
                            Text(subtitle(of: cluster))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .opacity(cluster.isEnabled ? 1 : 0.5)
                        Spacer()
                        Toggle("Show \(cluster.name) in menu", isOn: isShown(cluster))
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .labelsHidden()
                            .help(
                                cluster.isEnabled ? "Shown in the menu" : "Hidden: not shown, checked or notified about"
                            )
                    }
                    .padding(.vertical, 2)
                    .tag(cluster.name)
                }
                .onMove { offsets, destination in
                    Task { await store.moveClusters(from: offsets, to: destination) }
                }
            }
            .contextMenu(forSelectionType: String.self) { names in
                if let name = names.first, let cluster = store.clusters.first(where: { $0.name == name }) {
                    Button("Edit…") { edit(name) }
                    Button(cluster.isEnabled ? "Hide" : "Show") {
                        Task { await store.setCluster(named: name, enabled: !cluster.isEnabled) }
                    }
                    Divider()
                    Button("Remove", role: .destructive) { remove(name) }
                }
            } primaryAction: { names in
                if let name = names.first { edit(name) }
            }
            .overlay {
                if store.clusters.isEmpty {
                    ContentUnavailableView(
                        "No Clusters", systemImage: "server.rack",
                        description: Text("Choose the clusters you use with the + button.")
                    )
                }
            }

            Divider()

            HStack(spacing: 12) {
                Button("Add Cluster", systemImage: "plus") { isBrowsing = true }
                Button("Remove Cluster", systemImage: "minus") {
                    if let selection { remove(selection) }
                }
                .disabled(selection == nil)
                Button("Edit…") {
                    if let selection { edit(selection) }
                }
                .labelStyle(.titleOnly)
                .disabled(selection == nil)

                Spacer()

                Menu("More", systemImage: "ellipsis.circle") {
                    Button("Show clusters.json in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([store.storage.configURL])
                    }
                    Button("Reload from Disk") { Task { await store.reloadConfig() } }
                }
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .padding(10)

            if let error = store.configError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding([.horizontal, .bottom], 10)
            }
        }
        .sheet(item: $editing) { target in
            ClusterEditor(store: store, original: target.original)
        }
        .sheet(isPresented: $isBrowsing) {
            if wantsCustomCluster {
                wantsCustomCluster = false
                editing = EditorTarget()
            }
        } content: {
            ClusterBrowser(store: store) { wantsCustomCluster = true }
        }
    }

    private func isShown(_ cluster: Cluster) -> Binding<Bool> {
        Binding {
            cluster.isEnabled
        } set: { enabled in
            Task { await store.setCluster(named: cluster.name, enabled: enabled) }
        }
    }

    private func edit(_ name: String) {
        guard let cluster = store.clusters.first(where: { $0.name == name }) else { return }
        editing = EditorTarget(original: cluster)
    }

    private func remove(_ name: String) {
        if selection == name { selection = nil }
        Task { await store.removeCluster(named: name) }
    }
}

/// Every cluster in the catalog, to switch on or off. Opened by the + button, so the
/// Clusters pane itself only lists what the user chose.
struct ClusterBrowser: View {
    let store: StatusStore
    /// Called when the user wants a cluster that is not listed.
    let addCustom: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    /// One heading of the list with the clusters under it, each with the site that reports it.
    private struct Result: Identifiable {
        struct Row: Identifiable {
            let site: Site
            let known: KnownCluster
            var id: String { known.id }
        }

        let group: SiteGroup
        let rows: [Row]
        var id: String { group.id }
    }

    /// The groups with the clusters that match the search; a group's name or country finds all of its clusters.
    private var results: [Result] {
        let query = search.trimmingCharacters(in: .whitespaces)
        return store.catalog.groups.compactMap { group in
            let wholeGroup =
                query.isEmpty || group.name.localizedCaseInsensitiveContains(query)
                || group.country.localizedCaseInsensitiveContains(query)
            let rows = group.sites.flatMap { site in
                site.clusters
                    .filter { wholeGroup || $0.name.localizedCaseInsensitiveContains(query) }
                    .map { Result.Row(site: site, known: $0) }
            }
            return rows.isEmpty ? nil : Result(group: group, rows: rows)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search", text: $search, prompt: Text("Search clusters, sites or countries"))
                .textFieldStyle(.roundedBorder)
                .padding(12)

            Divider()

            List {
                ForEach(results) { result in
                    Section {
                        ForEach(result.rows) { row in
                            Toggle(row.known.name, isOn: isShown(row.known, at: row.site))
                        }
                    } header: {
                        Text("\(result.group.name) · \(result.group.country)")
                    } footer: {
                        Text(result.group.sites.first?.format.summary ?? "")
                    }
                }
            }
            .overlay {
                if results.isEmpty {
                    ContentUnavailableView(
                        "No Match", systemImage: "magnifyingglass",
                        description: Text("A cluster that is not listed can still be added as a custom cluster.")
                    )
                }
            }

            Divider()

            HStack {
                Button("Custom Cluster…") {
                    addCustom()
                    dismiss()
                }
                .help("Add a cluster that is not listed, or one with only jobs and no status page")
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 460, height: 560)
    }

    private func isShown(_ known: KnownCluster, at site: Site) -> Binding<Bool> {
        Binding {
            store.isShown(known)
        } set: { shown in
            Task { await store.setKnownCluster(known, at: site, shown: shown) }
        }
    }
}

struct ClusterEditor: View {
    let store: StatusStore
    let original: Cluster?
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    /// A `Site.id`, or nil for a cluster without a status page.
    @State private var site: String?
    @State private var match: String
    @State private var statusPage: String
    @State private var certificate: String
    @State private var isEnabled: Bool
    @State private var sshHost: String

    init(store: StatusStore, original: Cluster?) {
        self.store = store
        self.original = original
        let site = original.map(\.site) ?? store.catalog.sites.first?.id
        _name = State(initialValue: original?.name ?? "")
        _site = State(initialValue: site)
        _match = State(initialValue: original?.match.joined(separator: ", ") ?? "")
        let page =
            original.map { $0.statusPage?.absoluteString ?? "" }
            ?? store.catalog.site(site)?.statusPage.absoluteString ?? ""
        _statusPage = State(initialValue: page)
        _certificate = State(initialValue: original?.certificate ?? "")
        _isEnabled = State(initialValue: original?.isEnabled ?? true)
        _sshHost = State(initialValue: original?.sshHost ?? "")
    }

    private var draft: Cluster {
        let name = name.trimmingCharacters(in: .whitespaces)
        let patterns = match.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let page = statusPage.trimmingCharacters(in: .whitespaces)
        let path = certificate.trimmingCharacters(in: .whitespaces)
        let host = sshHost.trimmingCharacters(in: .whitespaces)
        return Cluster(
            name: name,
            site: site,
            // With no pattern, fall back to the name rather than matching the whole feed.
            match: patterns.isEmpty && !name.isEmpty ? [name] : patterns,
            statusPage: page.isEmpty ? nil : URL(string: page),
            certificate: path.isEmpty ? nil : path,
            sshHost: host.isEmpty ? nil : host,
            isEnabled: isEnabled
        )
    }

    private var problem: String? {
        store.validationError(for: draft, replacing: original?.name)
    }

    private var selectedSite: Site? { store.catalog.site(site) }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $name, prompt: Text("JUWELS"))
                    Picker("Site", selection: $site) {
                        ForEach(store.catalog.sites) { site in
                            Text(site.name).tag(String?.some(site.id))
                        }
                        Divider()
                        Text("None (jobs only)").tag(String?.none)
                    }
                    .onChange(of: site) { old, new in
                        // Follow the site's own page unless the user typed a different one.
                        let previous = store.catalog.site(old)?.statusPage.absoluteString
                        if statusPage.isEmpty || statusPage == previous {
                            statusPage = store.catalog.site(new)?.statusPage.absoluteString ?? ""
                        }
                    }
                } footer: {
                    Text(
                        selectedSite.map { "Provides: \($0.format.summary)." }
                            ?? "No status page; only your jobs and certificate. Give it an SSH host below."
                    )
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let selectedSite {
                    Section {
                        TextField("Match", text: $match, prompt: Text(name.isEmpty ? "Same as name" : name))
                    } footer: {
                        Text("Comma-separated, case-insensitive. \(selectedSite.matchHint)")
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                Section {
                    Toggle("Show in menu", isOn: $isEnabled)
                }

                Section {
                    TextField("Status page", text: $statusPage, prompt: Text("https://…"))
                    LabeledContent("SSH certificate") {
                        HStack {
                            TextField("SSH certificate", text: $certificate, prompt: Text("Optional"))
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
                    TextField("SSH host", text: $sshHost, prompt: Text("Optional alias from ~/.ssh/config"))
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
                if let problem, !name.isEmpty {
                    Text(problem).font(.caption).foregroundStyle(.red)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(original == nil ? "Add" : "Save") {
                    let cluster = draft
                    Task { await store.saveCluster(cluster, replacing: original?.name) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(problem != nil)
            }
            .padding(12)
        }
        .frame(width: 460, height: 640)
    }

    private func chooseCertificate() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL.homeDirectory.appending(path: ".ssh")
        panel.showsHiddenFiles = true
        panel.allowsMultipleSelection = false
        panel.message = "Choose an SSH certificate (a file ending in -cert.pub)"
        if panel.runModal() == .OK, let url = panel.url {
            certificate = url.path.replacingOccurrences(of: URL.homeDirectory.path, with: "~")
        }
    }
}

// MARK: - Jobs

struct JobsPane: View {
    @Bindable var store: StatusStore

    private var jobs: Binding<JobPreferences> { $store.preferences.jobs }
    private var hostCount: Int { store.clusters.count { $0.sshHost != nil } }

    var body: some View {
        Form {
            Section {
                Picker(selection: jobs.checkMinutes) {
                    ForEach(JobPreferences.checkChoices, id: \.self) { minutes in
                        Text(duration(seconds: minutes * 60)).tag(minutes)
                    }
                } label: {
                    Text("When the menu opens, check at most every")
                    Text("Per cluster. Jobs are never checked in the background.")
                }
                Picker(selection: jobs.connectTimeoutSeconds) {
                    ForEach(JobPreferences.connectTimeoutChoices, id: \.self) { seconds in
                        Text(duration(seconds: seconds)).tag(seconds)
                    }
                } label: {
                    Text("Give up connecting after")
                }
            } header: {
                Text("Login nodes")
            } footer: {
                Text(
                    hostCount == 0
                        ? "No cluster has an SSH host yet. Add one in Clusters to see your jobs."
                        : "Used by \(hostCount) cluster\(hostCount == 1 ? "" : "s") with an SSH host. After a failed check the wait doubles, up to 1 hour."
                )
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section {
                Picker(selection: jobs.certificateMarginMinutes) {
                    ForEach(JobPreferences.certificateMarginChoices, id: \.self) { minutes in
                        Text(minutes == 0 ? "It has not expired" : "\(duration(seconds: minutes * 60)) are left").tag(
                            minutes)
                    }
                } label: {
                    Text("Connect only while")
                    Text("Of the cluster's SSH certificate")
                }
            } header: {
                Text("Certificate")
            } footer: {
                Text(marginNote)
                    .foregroundStyle(store.preferences.jobs.certificateMarginMinutes < 120 ? .orange : .secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section("Menu") {
                Picker("Jobs listed per cluster", selection: jobs.listedJobs) {
                    ForEach(JobPreferences.listedChoices, id: \.self) { count in
                        Text("\(count)").tag(count)
                    }
                }
            }

            Section {
                Button("Restore Defaults") { store.preferences.jobs = JobPreferences() }
                    .disabled(store.preferences.jobs == JobPreferences())
            }
        }
        .formStyle(.grouped)
    }

    private var marginNote: String {
        if store.preferences.jobs.certificateMarginMinutes < 120 {
            return
                "Below 2 hours, a login helper that renews certificates on ssh may sign in (password and one-time code) when HPCBar connects."
        }
        return
            "Login helpers usually renew a certificate once it has under 2 hours left. Staying above that means HPCBar never causes a sign-in."
    }
}

// MARK: - Notifications

struct NotificationsPane: View {
    @Bindable var store: StatusStore
    @State private var permission = Notifier.Permission.allowed

    private var settings: Binding<NotificationPreferences> { $store.preferences.notifications }

    var body: some View {
        Form {
            Section {
                Toggle("Allow notifications", isOn: settings.enabled)
                    .onChange(of: store.preferences.notifications.enabled) { _, enabled in
                        guard enabled else { return }
                        Task {
                            await store.notifier.requestPermission()
                            permission = await store.notifier.permission()
                        }
                    }
                permissionNote
            }

            Section("Notify me about") {
                ForEach(NotificationKind.allCases.filter { $0 != .certificateExpiring }) { kind in
                    Toggle(isOn: isOn(kind)) {
                        Text(kind.title)
                        Text(kind.detail)
                    }
                }
                Picker(selection: certificateWarning) {
                    Text("Never").tag(0)
                    Divider()
                    Text("15 minutes before").tag(15)
                    Text("30 minutes before").tag(30)
                    Text("1 hour before").tag(60)
                    Text("2 hours before").tag(120)
                } label: {
                    Text("SSH certificate expiring")
                    Text("Warn before a certificate expires")
                }
            }
            .disabled(!store.preferences.notifications.enabled)

            if !store.visibleClusters.isEmpty {
                Section("Clusters") {
                    ForEach(store.visibleClusters) { cluster in
                        Toggle(cluster.name, isOn: isOn(cluster))
                    }
                }
                .disabled(!store.preferences.notifications.enabled)
            }

            Section {
                Button("Send Test Notification") { store.notifier.sendTest() }
                    .disabled(permission != .allowed)
            }
        }
        .formStyle(.grouped)
        .task { permission = await store.notifier.permission() }
    }

    @ViewBuilder
    private var permissionNote: some View {
        switch permission {
        case .denied:
            HStack {
                Label("Notifications for HPCBar are turned off in System Settings.", systemImage: "bell.slash")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Open System Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        case .unavailable:
            Text("Notifications are available when HPCBar runs as an app bundle.")
                .font(.callout)
                .foregroundStyle(.secondary)
        case .allowed, .notAsked:
            EmptyView()
        }
    }

    /// Minutes before expiry to warn, with 0 meaning never.
    private var certificateWarning: Binding<Int> {
        Binding {
            let settings = store.preferences.notifications
            return settings.disabledKinds.contains(.certificateExpiring) ? 0 : settings.certificateLeadMinutes
        } set: { minutes in
            if minutes == 0 {
                store.preferences.notifications.disabledKinds.insert(.certificateExpiring)
            } else {
                store.preferences.notifications.disabledKinds.remove(.certificateExpiring)
                store.preferences.notifications.certificateLeadMinutes = minutes
            }
        }
    }

    private func isOn(_ kind: NotificationKind) -> Binding<Bool> {
        Binding {
            !store.preferences.notifications.disabledKinds.contains(kind)
        } set: { enabled in
            if enabled {
                store.preferences.notifications.disabledKinds.remove(kind)
            } else {
                store.preferences.notifications.disabledKinds.insert(kind)
            }
        }
    }

    private func isOn(_ cluster: Cluster) -> Binding<Bool> {
        Binding {
            !store.preferences.notifications.mutedClusters.contains(cluster.name)
        } set: { enabled in
            if enabled {
                store.preferences.notifications.mutedClusters.remove(cluster.name)
            } else {
                store.preferences.notifications.mutedClusters.insert(cluster.name)
            }
        }
    }
}

// MARK: - About

struct AboutPane: View {
    let store: StatusStore

    private var version: String {
        let info = Bundle.main.infoDictionary
        guard let short = info?["CFBundleShortVersionString"] as? String else { return "Development build" }
        let build = info?["CFBundleVersion"] as? String
        return build.map { "Version \(short) (\($0))" } ?? "Version \(short)"
    }

    /// The bundle's icon. A bare `swift run` binary has none, so it falls back to the symbol.
    @ViewBuilder private var appIcon: some View {
        if Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") != nil {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 80, height: 80)
        } else {
            Image(systemName: "server.rack")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.tint)
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            appIcon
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
                    Button("Show Data Folder in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([store.storage.directory])
                    }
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
}
