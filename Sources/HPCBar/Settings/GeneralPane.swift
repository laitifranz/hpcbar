import HPCBarCore
import SwiftUI

struct GeneralPane: View {
    @Bindable var store: StatusStore
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var loginError: String?

    /// A custom binding because resuming is asynchronous: it refreshes straight away.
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
            SaveErrorSection(error: store.preferencesError)

            Section {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .disabled(!LoginItem.isAvailable)
                    .onChange(of: launchAtLogin) { _, enabled in
                        setLaunchAtLogin(enabled)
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
                        Text(Phrases.duration(seconds: seconds)).tag(seconds)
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

    /// Registers or unregisters the login item, and puts the switch back when that fails.
    private func setLaunchAtLogin(_ enabled: Bool) {
        guard enabled != LoginItem.isEnabled else { return }
        do {
            try LoginItem.setEnabled(enabled)
            loginError = nil
        } catch {
            loginError = error.localizedDescription
            launchAtLogin = LoginItem.isEnabled
        }
    }
}
