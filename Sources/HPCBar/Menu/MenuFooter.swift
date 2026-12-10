import AppKit
import HPCBarCore
import SwiftUI

/// The bottom row of the menu: how fresh the data is, refresh, and everything else in a menu.
struct MenuFooter: View {
    let store: StatusStore
    let openSettings: () -> Void
    /// Shown for a few seconds in place of the update time, as the answer to a press of refresh.
    @State private var notice: String?

    private var updatedText: String {
        Phrases.updated(
            newest: store.newestUpdate, notCurrent: store.clustersNotCurrent, of: store.clustersWithFeed.count,
            now: store.now)
    }

    private var isBusy: Bool { store.isRefreshing || store.isRefreshingJobs }

    private var refreshHelp: String {
        let wait = Phrases.duration(seconds: store.preferences.manualRefreshSeconds)
        return String(localized: "Each feed and each login node is contacted at most once every \(wait)")
    }

    var body: some View {
        HStack(spacing: Metrics.menuSpacing) {
            Text(notice ?? updatedText)
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            // The button keeps its place while hidden, so the footer does not move.
            Button("Refresh", systemImage: "arrow.clockwise", action: refresh)
                .disabled(store.isPaused || isBusy)
                .opacity(isBusy ? 0 : 1)
                .help(refreshHelp)
                .overlay {
                    if isBusy {
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityLabel("Refreshing")
                    }
                }

            Menu("More", systemImage: "ellipsis.circle") {
                if store.isPaused {
                    Button("Resume Updates", action: store.resumeNow)
                } else {
                    Menu("Pause Updates") {
                        Button("For 1 Hour") { pause(hours: 1) }
                        Button("For 8 Hours") { pause(hours: 8) }
                        Button("Until I Resume") { pause(hours: nil) }
                    }
                }
                Divider()
                Button("Settings…", action: openSettings)
                    .keyboardShortcut(",")
                Divider()
                Button("Quit HPCBar", action: quit)
                    .keyboardShortcut("q")
            }
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .task(id: notice) {
            guard notice != nil else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { notice = nil }
        }
    }

    private func refresh() {
        Task {
            guard let next = await store.refreshOnDemand() else { return }
            let text = Phrases.refreshTooSoon(next: next, now: store.now)
            notice = text
            AccessibilityNotification.Announcement(text).post()
        }
    }

    /// Nil pauses until the user resumes.
    private func pause(hours: Double?) {
        store.pause(until: hours.map { .now.addingTimeInterval($0 * 3600) })
    }

    private func quit() {
        NSApplication.shared.terminate(nil)
    }
}
