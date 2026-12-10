import HPCBarCore
import SwiftUI

struct JobsPane: View {
    @Bindable var store: StatusStore

    private var jobs: Binding<JobPreferences> { $store.preferences.jobs }
    private var hostCount: Int { store.clusters.count { $0.sshHost != nil } }

    private var hostNote: String {
        switch hostCount {
        case 0: String(localized: "No cluster has an SSH host yet. Add one in Clusters to see your jobs.")
        case 1:
            String(
                localized: "Used by 1 cluster with an SSH host. After a failed check the wait doubles, up to 1 hour.")
        default:
            String(
                localized:
                    "Used by \(hostCount) clusters with an SSH host. After a failed check the wait doubles, up to 1 hour."
            )
        }
    }

    /// Below two hours a login helper may renew the certificate, and so sign in, when HPCBar connects.
    private var marginIsRisky: Bool { store.preferences.jobs.certificateMarginMinutes < 120 }

    private var marginNote: String {
        marginIsRisky
            ? String(
                localized:
                    "Below 2 hours, a login helper that renews certificates on ssh may sign in (password and one-time code) when HPCBar connects."
            )
            : String(
                localized:
                    "Login helpers usually renew a certificate once it has under 2 hours left. Staying above that means HPCBar never causes a sign-in."
            )
    }

    var body: some View {
        Form {
            SaveErrorSection(error: store.preferencesError)

            Section {
                Picker(selection: jobs.checkMinutes) {
                    ForEach(JobPreferences.checkChoices, id: \.self) { minutes in
                        Text(Phrases.duration(seconds: minutes * 60)).tag(minutes)
                    }
                } label: {
                    Text("When the menu opens, check at most every")
                    Text("Per cluster. Jobs are never checked in the background.")
                }
                Picker(selection: jobs.connectTimeoutSeconds) {
                    ForEach(JobPreferences.connectTimeoutChoices, id: \.self) { seconds in
                        Text(Phrases.duration(seconds: seconds)).tag(seconds)
                    }
                } label: {
                    Text("Give up connecting after")
                }
            } header: {
                Text("Login nodes")
            } footer: {
                Text(hostNote)
                    .sectionFooter()
            }

            Section {
                Picker(selection: jobs.certificateMarginMinutes) {
                    ForEach(JobPreferences.certificateMarginChoices, id: \.self) { minutes in
                        Text(marginChoice(minutes)).tag(minutes)
                    }
                } label: {
                    Text("Connect only while")
                    Text("Of the cluster's SSH certificate")
                }
            } header: {
                Text("Certificate")
            } footer: {
                Text(marginNote)
                    .foregroundStyle(marginIsRisky ? .orange : .secondary)
                    .sectionFooter()
            }

            Section("Menu") {
                Picker("Jobs listed per cluster", selection: jobs.listedJobs) {
                    ForEach(JobPreferences.listedChoices, id: \.self) { count in
                        Text(count, format: .number).tag(count)
                    }
                }
            }

            Section {
                Button("Restore Defaults", action: restoreDefaults)
                    .disabled(store.preferences.jobs == JobPreferences())
            }
        }
        .formStyle(.grouped)
    }

    private func marginChoice(_ minutes: Int) -> String {
        minutes == 0
            ? String(localized: "It has not expired")
            : String(localized: "\(Phrases.duration(seconds: minutes * 60)) are left")
    }

    private func restoreDefaults() {
        store.preferences.jobs = JobPreferences()
    }
}
