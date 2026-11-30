import HPCBarCore
import SwiftUI

struct GeneralPane: View {
    @Bindable var store: StatusStore

    /// A custom binding because resuming is asynchronous: it refreshes straight away.
    private var isPaused: Binding<Bool> {
        Binding {
            store.isPaused
        } set: { paused in
            if paused {
                store.pause(until: nil)
            } else {
                store.resumeNow()
            }
        }
    }

    var body: some View {
        Form {
            SaveErrorSection(error: store.preferencesError)

            Section {
                LaunchAtLoginToggle()
            }

            Section {
                Picker("Check status every", selection: $store.preferences.refreshMinutes) {
                    ForEach(Preferences.refreshChoices, id: \.self) { minutes in
                        Text(Phrases.duration(seconds: minutes * 60)).tag(minutes)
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
                .sectionFooter()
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
