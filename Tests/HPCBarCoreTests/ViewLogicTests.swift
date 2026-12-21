import Foundation
import Testing

@testable import HPCBarCore

// The logic behind the settings and the menu, kept out of the views so it can be tested here.

private let now = try! Date("2026-11-27T12:00:00Z", strategy: .iso8601)

@Suite struct ClusterDraftTests {
    let catalog = Catalog.builtIn

    @Test func aNewDraftStartsWithNoSiteAndNoStatusPage() {
        let draft = ClusterDraft(editing: nil)
        #expect(draft.name.isEmpty)
        #expect(draft.site == nil)
        #expect(draft.statusPage.isEmpty)
        #expect(draft.isEnabled)
    }

    @Test func pickingASiteOnANewDraftFillsInItsStatusPage() throws {
        let first = try #require(catalog.sites.first)
        var draft = ClusterDraft(editing: nil)
        draft.site = first.id
        draft.followStatusPage(from: nil, in: catalog)
        #expect(draft.statusPage == first.statusPage.absoluteString)
    }

    @Test func editingAndSavingUnchangedGivesTheSameCluster() {
        let original = Cluster(
            name: "Leonardo", site: "cineca", match: ["Leonardo", "DCGP"],
            statusPage: URL(string: "https://example.org/status"), certificate: "~/.ssh/id-cert.pub",
            sshHost: "leonardo", isEnabled: false
        )
        #expect(ClusterDraft(editing: original).cluster == original)
        let jobsOnly = Cluster(name: "Lab", site: nil, match: [], sshHost: "lab")
        let draft = ClusterDraft(editing: jobsOnly)
        #expect(draft.site == nil)
        #expect(draft.statusPage.isEmpty)
    }

    @Test func fieldsAreTrimmedAndBlankOnesBecomeNil() {
        var draft = ClusterDraft(editing: nil)
        draft.name = "  JUWELS "
        draft.match = " Booster , ,Cluster "
        draft.statusPage = " "
        draft.certificate = "  "
        draft.sshHost = " juwels "
        let cluster = draft.cluster
        #expect(cluster.name == "JUWELS")
        #expect(cluster.match == ["Booster", "Cluster"])
        #expect(cluster.statusPage == nil)
        #expect(cluster.certificate == nil)
        #expect(cluster.sshHost == "juwels")
    }

    @Test func withNoPatternTheNameIsThePattern() {
        var draft = ClusterDraft(editing: nil)
        draft.name = "JUWELS"
        #expect(draft.cluster.match == ["JUWELS"])
        draft.name = ""
        #expect(draft.cluster.match.isEmpty)
    }

    @Test func theStatusPageFollowsTheSiteUnlessTyped() throws {
        let sites = catalog.sites
        let (first, second) = (try #require(sites.first), try #require(sites.dropFirst().first))
        var draft = ClusterDraft(editing: nil)
        draft.site = second.id
        draft.followStatusPage(from: first.id, in: catalog)
        #expect(draft.statusPage == second.statusPage.absoluteString)

        draft.statusPage = "https://example.org/mine"
        draft.site = first.id
        draft.followStatusPage(from: second.id, in: catalog)
        #expect(draft.statusPage == "https://example.org/mine")

        draft.statusPage = second.statusPage.absoluteString
        draft.site = nil
        draft.followStatusPage(from: second.id, in: catalog)
        #expect(draft.statusPage.isEmpty)
    }

    @Test func aChosenCertificateIsWrittenRelativeToHome() {
        let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)
        var draft = ClusterDraft(editing: nil)
        draft.setCertificate(file: URL(filePath: "/Users/someone/.ssh/id-cert.pub"), home: home)
        #expect(draft.certificate == "~/.ssh/id-cert.pub")
        draft.setCertificate(file: URL(filePath: "/Users/someone-else/.ssh/id-cert.pub"), home: home)
        #expect(draft.certificate == "/Users/someone-else/.ssh/id-cert.pub")
    }
}

@Suite struct CatalogSearchTests {
    let catalog = Catalog.builtIn

    @Test func anEmptySearchListsEveryKnownCluster() {
        let all = catalog.search("  ")
        #expect(all.flatMap(\.rows).count == catalog.sites.flatMap(\.clusters).count)
        #expect(all.allSatisfy { !$0.rows.isEmpty && !$0.summary.isEmpty })
    }

    @Test func aClusterNameFindsOnlyThatCluster() throws {
        let known = try #require(catalog.sites.first?.clusters.first)
        let rows = catalog.search(known.name.lowercased()).flatMap(\.rows)
        #expect(rows.contains { $0.known.name == known.name })
        #expect(rows.count < catalog.sites.flatMap(\.clusters).count)
    }

    @Test func aCountryFindsAllOfItsGroups() throws {
        let group = try #require(catalog.groups.first)
        let found = try #require(catalog.search(group.country).first { $0.id == group.id })
        #expect(found.rows.count == group.sites.flatMap(\.clusters).count)
    }

    @Test func nothingMatchesNonsense() {
        #expect(catalog.search("no-such-cluster-anywhere").isEmpty)
    }
}

@Suite struct NotificationSwitchTests {
    @Test func kindsAndClustersSwitchOnAndOff() {
        var preferences = NotificationPreferences()
        #expect(preferences[notifiesAbout: .announcement])
        preferences[notifiesAbout: .announcement] = false
        #expect(preferences.disabledKinds == [.announcement, .certificateExpiring])
        preferences[notifiesAbout: .announcement] = true
        #expect(preferences.disabledKinds == [.certificateExpiring])

        #expect(preferences[notifiesAboutCluster: "JUPITER"])
        preferences[notifiesAboutCluster: "JUPITER"] = false
        #expect(preferences.mutedClusters == ["JUPITER"])
        preferences[notifiesAboutCluster: "JUPITER"] = true
        #expect(preferences.mutedClusters.isEmpty)
    }

    @Test func theCertificateWarningIsNotAPlainSwitch() {
        #expect(!NotificationPreferences.switchableKinds.contains(.certificateExpiring))
        #expect(NotificationPreferences.switchableKinds.count == NotificationKind.allCases.count - 1)
    }

    @Test func zeroMinutesSwitchesTheCertificateWarningOffAndKeepsTheLeadTime() {
        var preferences = NotificationPreferences()
        // Off to begin with, with an hour ready for when it is switched on.
        #expect(preferences.certificateWarningMinutes == 0)
        #expect(preferences.certificateLeadMinutes == 60)
        preferences.certificateWarningMinutes = 30
        #expect(preferences.certificateLeadMinutes == 30)
        preferences.certificateWarningMinutes = 0
        #expect(preferences.disabledKinds == [.certificateExpiring])
        #expect(preferences.certificateLeadMinutes == 30)
        #expect(preferences.certificateWarningMinutes == 0)
        preferences.certificateWarningMinutes = 120
        #expect(preferences.disabledKinds.isEmpty)
        #expect(preferences.certificateWarningMinutes == 120)
    }
}

@Suite struct PhrasesTests {
    @Test func anythingWithinAMinuteIsJustNow() {
        #expect(Phrases.relative(now.addingTimeInterval(-59), to: now) == "just now")
        #expect(Phrases.relative(now.addingTimeInterval(59), to: now) == "just now")
        #expect(Phrases.relative(now.addingTimeInterval(-3600), to: now) != "just now")
    }

    @Test func theFooterCountsClustersBehindWithoutNamingThem() {
        let hoursAgo = now.addingTimeInterval(-12 * 3600)
        func line(_ newest: Date?, _ behind: Int, of total: Int) -> String {
            Phrases.updated(newest: newest, jobs: nil, notCurrent: behind, of: total, now: now).line
        }
        #expect(line(nil, 0, of: 3) == "Status not checked yet")
        #expect(line(now, 0, of: 3) == "Status just now")
        #expect(line(now, 1, of: 3) == "Status just now · 1 not current")
        #expect(line(now, 9, of: 10) == "Status just now · 9 not current")
        // Every cluster behind: the time says it.
        let all = line(hoursAgo, 3, of: 3)
        #expect(all.hasPrefix("Status ") && !all.contains("not current"))
    }

    @Test func theFooterGivesTheJobsTheirOwnTime() {
        let earlier = now.addingTimeInterval(-25 * 60)
        let current = Phrases.updated(newest: earlier, jobs: now, notCurrent: 0, of: 3, now: now)
        #expect(current.line.hasPrefix("Status ") && current.line.hasSuffix(" · Jobs just now"))
        #expect(current.tooltip == nil)
        // A count of clusters behind takes the jobs' place, and they move to the tooltip.
        let behind = Phrases.updated(newest: earlier, jobs: now, notCurrent: 1, of: 3, now: now)
        #expect(behind.line.hasSuffix(" · 1 not current"))
        #expect(behind.tooltip == "Jobs checked just now")
        let never = Phrases.updated(newest: nil, jobs: now, notCurrent: 0, of: 3, now: now)
        #expect(never.line == "Status not checked yet" && never.tooltip == "Jobs checked just now")
        #expect(Phrases.updated(newest: nil, jobs: nil, notCurrent: 0, of: 3, now: now).tooltip == nil)
    }

    @Test func aRunningMaintenanceNamesTheDayOnlyWhenItEndsAnotherDay() {
        let today = Calendar.current.startOfDay(for: now)
        let morning = today.addingTimeInterval(10 * 3600)
        func text(endingAt end: Date) -> String {
            Phrases.maintenance(Maintenance(title: "Work", start: today, end: end), now: morning)
        }
        let evening = today.addingTimeInterval(18 * 3600)
        #expect(
            text(endingAt: evening)
                == "Maintenance in progress until \(evening.formatted(date: .omitted, time: .shortened))")
        let later = evening.addingTimeInterval(2 * 86400)
        let day = later.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
        #expect(text(endingAt: later) == "Maintenance in progress until \(day)")
        #expect(day != later.formatted(date: .omitted, time: .shortened))
    }

    @Test func aMaintenanceTooltipAddsItsDetailsToItsTitle() {
        let window = Maintenance(title: "Work", start: now)
        #expect(Phrases.maintenanceHelp(window) == "Work")
        var detailed = window
        detailed.details = "Login nodes: Partial outage"
        #expect(Phrases.maintenanceHelp(detailed) == "Work\n\nLogin nodes: Partial outage")
    }

    @Test func aMaintenanceSavedWithoutDetailsStillDecodes() throws {
        let json = #"{"title": "Work", "start": 0, "end": 3600}"#
        let window = try JSONDecoder().decode(Maintenance.self, from: Data(json.utf8))
        #expect(window.title == "Work")
        #expect(window.details == nil)
    }

    @Test func aPauseWithoutAnEndNamesNone() {
        #expect(Phrases.paused(until: nil) == "Updates paused")
        #expect(Phrases.paused(until: .distantFuture) == "Updates paused")
        #expect(Phrases.paused(until: now).hasPrefix("Updates paused until "))
    }

    @Test func theSubtitleSaysWhereStatusComesFrom() throws {
        let site = try #require(Catalog.builtIn.sites.first)
        let watched = Cluster(name: "A", site: site.id, match: ["A", "B"])
        #expect(Phrases.subtitle(of: watched, site: site) == "\(site.name) · A, B")
        #expect(Phrases.subtitle(of: Cluster(name: "A", site: site.id, match: []), site: site) == site.name)
        #expect(Phrases.subtitle(of: Cluster(name: "A", site: "gone", match: []), site: nil) == "Unknown site “gone”")
        #expect(
            Phrases.subtitle(of: Cluster(name: "A", site: nil, match: [], sshHost: "lab"), site: nil)
                == "Jobs only · lab")
        #expect(Phrases.subtitle(of: Cluster(name: "A", site: nil, match: []), site: nil) == "Jobs only · no SSH host")
    }

    @Test func aJobSaysWhatItIsWaitingFor() {
        func job(_ state: String, end: Date? = nil, start: Date? = nil, reason: String? = nil) -> Job {
            Job(id: "1", name: "train", state: state, partition: "gpu", end: end, start: start, reason: reason)
        }
        #expect(Phrases.detail(of: job("RUNNING"), now: now) == "Running")
        #expect(Phrases.detail(of: job("RUNNING", end: now.addingTimeInterval(-5)), now: now) == "ending")
        #expect(Phrases.detail(of: job("RUNNING", end: now.addingTimeInterval(7200)), now: now).hasPrefix("ends "))
        #expect(Phrases.detail(of: job("PENDING", reason: "Priority"), now: now) == "Pending (Priority)")
        #expect(Phrases.detail(of: job("PENDING"), now: now) == "Pending")
        #expect(Phrases.detail(of: job("PENDING", start: now.addingTimeInterval(7200)), now: now).hasPrefix("starts "))
        // An estimated start that has passed says nothing any more.
        #expect(
            Phrases.detail(of: job("PENDING", start: now.addingTimeInterval(-60), reason: "Resources"), now: now)
                == "Pending (Resources)")
        #expect(Phrases.detail(of: job("SUSPENDED"), now: now) == "Suspended")
    }

    @Test func aRefreshPressedTooSoonSaysWhenToTryAgain() {
        func text(_ seconds: TimeInterval) -> String {
            Phrases.refreshTooSoon(next: now.addingTimeInterval(seconds), now: now)
        }
        #expect(text(40) == "Just checked. Refresh again in \(Phrases.duration(seconds: 40)).")
        // Above a minute it is rounded up to whole minutes.
        #expect(text(61) == "Just checked. Refresh again in \(Phrases.duration(seconds: 120)).")
        #expect(text(0.2) == "Just checked. Refresh again in \(Phrases.duration(seconds: 1)).")
    }

    @Test func anOutdatedHealthSaysHowOldItIs() {
        let fetched = now.addingTimeInterval(-3 * 3600)
        #expect(Phrases.health(.ok, fetchedAt: fetched, outdated: false, now: now) == Health.ok.label)
        #expect(
            Phrases.health(.ok, fetchedAt: fetched, outdated: true, now: now)
                == "\(Health.ok.label) · \(Phrases.relative(fetched, to: now))")
    }

    @Test func theJobsPlaceholderSaysWhetherJobsAreBeingRead() {
        #expect(Phrases.jobsPlaceholder(loading: true) == "Checking jobs…")
        #expect(Phrases.jobsPlaceholder(loading: false) == "Jobs not loaded yet")
    }

    @Test func theFooterNamesWhatARefreshIsWaitingFor() {
        var activity = RefreshActivity()
        #expect(Phrases.activity(activity).isEmpty)

        activity.startFeeds([.init(id: "a", name: "CINECA"), .init(id: "b", name: "NERSC")])
        activity.startJobs([.init(id: "Leonardo", name: "Leonardo")])
        #expect(
            Phrases.activity(activity) == ["Reading the status of CINECA and NERSC…", "Asking Leonardo for jobs…"])

        // Once one answers, only the other is named: what stays is the slow one.
        activity.finishFeed("a")
        activity.finishJobs("Leonardo")
        #expect(Phrases.activity(activity) == ["Reading the status of NERSC…"])

        activity.startJobs((1...4).map { .init(id: "\($0)", name: "C\($0)") })
        #expect(Phrases.activity(activity).last == "Asking 4 clusters for jobs…")

        activity.finishFeed("b")
        activity.startJobs([])
        #expect(activity.isEmpty)
    }

    @Test func theJobsSummaryCountsRunningAndPending() {
        let jobs = [
            Job(id: "1", name: "a", state: "RUNNING", partition: "gpu"),
            Job(id: "2", name: "b", state: "PENDING", partition: "gpu"),
            Job(id: "3", name: "c", state: "PENDING", partition: "gpu"),
        ]
        #expect(
            Phrases.jobsSummary(JobSnapshot(jobs: jobs, fetchedAt: now), now: now) == "1 running, 2 pending · just now")
        #expect(Phrases.jobsSummary(JobSnapshot(jobs: [], fetchedAt: now), now: now) == "No jobs · just now")
    }

    @Test func aMaintenanceIsInProgressOrAhead() {
        let running = Maintenance(title: "Upgrade", start: now.addingTimeInterval(-60))
        #expect(Phrases.maintenance(running, now: now) == "Maintenance in progress")
        let ending = Maintenance(
            title: "Upgrade", start: now.addingTimeInterval(-60), end: now.addingTimeInterval(3600))
        #expect(Phrases.maintenance(ending, now: now).hasPrefix("Maintenance in progress until "))
        let ahead = Maintenance(title: "Upgrade", start: now.addingTimeInterval(86400))
        let text = Phrases.maintenance(ahead, now: now)
        #expect(text.hasPrefix("Maintenance ") && !text.contains("in progress"))
    }
}

@Suite struct WelcomeTests {
    let examples = Cluster.defaults
    let own = Cluster(name: "Lab cluster", site: nil, match: [], sshHost: "lab")

    @Test func aNewInstallationStartsWithExamplesOnly() throws {
        #expect(!examples.isEmpty)
        #expect(examples.allSatisfy(Welcome.isExample))
        #expect(!Welcome.hasOwnClusters(examples))
        #expect(Welcome.note(for: examples).hasPrefix("These are examples"))
        #expect(Welcome.note(for: [try #require(examples.first)]).hasPrefix("This is an example"))
    }

    @Test func anEditedExampleIsTheUsers() throws {
        var edited = try #require(examples.first)
        edited.sshHost = "login"
        #expect(!Welcome.isExample(edited))
        #expect(Welcome.hasOwnClusters([edited]))
    }

    @Test func theNoteFollowsWhatIsLeft() {
        #expect(Welcome.note(for: examples + [own]).hasPrefix("Remove the examples"))
        #expect(Welcome.note(for: Array(examples.prefix(1)) + [own]).hasPrefix("Remove the example "))
        #expect(Welcome.note(for: [own]).contains("Settings → Clusters"))
        #expect(Welcome.note(for: []).hasPrefix("Add the clusters you use"))
        #expect(Welcome.hasOwnClusters(examples + [own]))
    }
}
