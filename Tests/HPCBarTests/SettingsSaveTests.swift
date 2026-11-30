import Foundation
import HPCBarCore
import Testing

@testable import HPCBar

@MainActor
@Suite struct SettingsSaveTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "hpcbar-\(UUID().uuidString)")

    private func makeStore(in directory: URL) -> StatusStore {
        StatusStore(storage: Storage(directory: directory), notifier: Notifier(available: false)) { _ in
            throw FeedError(message: "offline")
        }
    }

    @Test func aSavedChangeReportsNothing() throws {
        let store = makeStore(in: root)
        store.preferences.showServices.toggle()
        #expect(store.preferencesError == nil)
        #expect(store.storage.loadPreferences() == store.preferences)
    }

    @Test func aFailedSaveIsReportedUntilASaveSucceeds() throws {
        // A file where the data folder should be: nothing can be written inside it.
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let blocker = root.appending(path: "blocker")
        try Data().write(to: blocker)
        let store = makeStore(in: blocker.appending(path: "HPCBar"))

        store.preferences.showServices.toggle()
        #expect(store.preferencesError?.hasPrefix("settings.json could not be saved") == true)

        try FileManager.default.removeItem(at: blocker)
        store.preferences.showServices.toggle()
        #expect(store.preferencesError == nil)
        #expect(store.storage.loadPreferences() == store.preferences)
    }
}
