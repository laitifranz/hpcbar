import Foundation
import Testing
@testable import HPCBarCore

// Fixtures are real responses; tests never touch the network. Those of JSC, NAISS and CINECA
// were saved on 2026-11-27, those of CHTC, UC Davis, FASRC and ACCESS on 2026-11-30 (see
// `savedLater`) and those of the Alliance and CSCS later that morning (see `savedXML`), the
// others on 2026-11-28 (see `saved`).
private let now = try! Date("2026-11-27T12:00:00Z", strategy: .iso8601)

/// A saved response: `<name>.json`, `<name>.xml` for a feed that is RSS or Atom, or `<name>.ics`
/// for a calendar.
private func fixture(_ name: String) throws -> Data {
    let found = ["json", "xml", "ics"].lazy.compactMap {
        Bundle.module.url(forResource: name, withExtension: $0, subdirectory: "Fixtures")
    }
    return try Data(contentsOf: #require(found.first))
}

/// The saved responses of a site, one per request: `<id>.json`, or `<id>-1.json`, `<id>-2.json`, …
private func siteFixtures(_ site: Site) throws -> [Data] {
    let count = site.requests.count
    return try count == 1 ? [fixture(site.id)] : (1...count).map { try fixture("\(site.id)-\($0)") }
}

private func siteFixtures(_ id: String) throws -> [Data] {
    try siteFixtures(#require(Catalog.builtIn.site(id)))
}

/// What `FeedClient` hands over for a site: its own saved responses, followed by those of its
/// supplement, which is a site of the catalog too (EuroHPC), so its fixture is that site's.
private func clientFixtures(_ site: Site) throws -> [Data] {
    guard !site.supplementRequests.isEmpty else { return try siteFixtures(site) }
    let supplement = try #require(Catalog.builtIn.sites.first { $0.requests == site.supplementRequests })
    return try siteFixtures(site) + siteFixtures(supplement)
}

/// When the fixtures of the sites added on 2026-11-28 were saved.
private let saved = try! Date("2026-11-28T18:05:00Z", strategy: .iso8601)

/// When the fixtures of the sites added on 2026-11-30 were saved.
private let savedLater = try! Date("2026-11-30T07:22:00Z", strategy: .iso8601)

/// When the XML fixtures of the Alliance and CSCS were saved.
private let savedXML = try! Date("2026-11-30T07:33:00Z", strategy: .iso8601)

private func date(_ string: String) -> Date {
    try! Date(string, strategy: .iso8601)
}

@Suite struct JSCFormatTests {
    let jupiter = Cluster(name: "JUPITER", site: "jsc", match: ["JUPITER"])

    @Test func selectsOnlyMatchingServices() throws {
        let status = try JSCFormat().parse(fixture("jsc"), for: jupiter, now: now)
        #expect(status.services.map(\.name) == ["JUPITER Booster", "JUPITER Cluster"])
    }

    @Test func reportsWorstHealth() throws {
        let status = try JSCFormat().parse(fixture("jsc"), for: jupiter, now: now)
        #expect(status.health == .major)
    }

    @Test func readsUpcomingMaintenance() throws {
        let status = try JSCFormat().parse(fixture("jsc"), for: jupiter, now: now)
        #expect(status.maintenances.map(\.title) == ["JUPITER Cluster maintenance"])
        #expect(status.nextMaintenance?.start == date("2026-12-07T08:00:00Z"))
    }

    @Test func dropsMaintenanceInThePast() throws {
        let later = date("2026-12-08T00:00:00Z")
        let status = try JSCFormat().parse(fixture("jsc"), for: jupiter, now: later)
        #expect(status.maintenances.isEmpty)
    }

    @Test func matchIsCaseInsensitiveAndAcceptsSeveralPatterns() throws {
        let cluster = Cluster(name: "JUWELS", site: "jsc", match: ["juwels cluster", "$SCRATCH"])
        let status = try JSCFormat().parse(fixture("jsc"), for: cluster, now: now)
        #expect(status.services.map(\.name) == ["$SCRATCH", "JUWELS Cluster"])
        #expect(status.health == .down)
    }

    @Test(arguments: [(0, Health.ok), (10, .ok), (20, .degraded), (30, .degraded), (40, .major), (50, .down)])
    func mapsHealthScale(value: Int, expected: Health) {
        #expect(JSCFormat.health(value) == expected)
    }
}

@Suite struct NAISSFormatTests {
    let arrhenius = Cluster(name: "Arrhenius", site: "naiss", match: ["Arrhenius"])

    @Test func keepsRecentMatchingNewsNewestFirst() throws {
        let status = try NAISSFormat().parse(fixture("naiss"), for: arrhenius, now: now)
        #expect(status.news.first?.title == "Security maintenance of Arrhenius login nodes")
        #expect(status.news.first?.date == date("2026-11-24T13:19:18+01:00"))
        #expect(status.news.allSatisfy { now.timeIntervalSince($0.date) <= 14 * 86400 })
        #expect(status.news == status.news.sorted { $0.date > $1.date })
    }

    @Test func reportsNoHealth() throws {
        let status = try NAISSFormat().parse(fixture("naiss"), for: arrhenius, now: now)
        #expect(status.health == nil)
    }

    @Test func excludesOtherSystems() throws {
        var provider = NAISSFormat()
        provider.maxAge = .infinity
        provider.maxItems = .max
        let status = try provider.parse(fixture("naiss"), for: arrhenius, now: now)
        #expect(status.news.count == 19)
    }
}

@Suite struct CinecaFormatTests {
    let leonardo = Cluster(name: "Leonardo", site: "cineca", match: ["Leonardo"])

    @Test func readsOnlyThisClustersMaintenance() throws {
        let status = try CinecaFormat().parse(fixture("cineca"), for: leonardo, now: now)
        #expect(status.maintenances.count == 1)
        let maintenance = try #require(status.nextMaintenance)
        #expect(maintenance.title == "Scheduled Maintenance of Leonardo, December 15th")
        #expect(maintenance.start == date("2026-12-15T07:00:00Z"))
        #expect(maintenance.end == date("2026-12-15T16:00:00Z"))
        #expect(maintenance.url != nil)
    }

    @Test func keepsMaintenanceInProgressAndDropsFinished() throws {
        let during = try CinecaFormat().parse(fixture("cineca"), for: leonardo, now: date("2026-12-15T10:00:00Z"))
        #expect(during.maintenances.count == 1)
        let after = try CinecaFormat().parse(fixture("cineca"), for: leonardo, now: date("2026-12-15T16:30:00Z"))
        #expect(after.maintenances.isEmpty)
    }
}

@Suite struct ICalendarFormatTests {
    /// When `cineca-fallback.ics` was saved.
    let saved = date("2026-12-11T16:28:00Z")
    let leonardo = Cluster(name: "Leonardo", site: "cineca", match: ["Leonardo"])

    private func calendar(_ events: String) -> Data {
        Data("BEGIN:VCALENDAR\r\nVERSION:2.0\r\n\(events)\r\nEND:VCALENDAR\r\n".utf8)
    }

    private func maintenances(_ events: String, now: Date? = nil) throws -> [Maintenance] {
        let all = Cluster(name: "All", site: "any", match: [])
        return try ICalendarFormat().parse(calendar(events), for: all, now: now ?? saved).maintenances
    }

    @Test func readsOnlyThisClustersMaintenance() throws {
        let status = try ICalendarFormat().parse(fixture("cineca-fallback"), for: leonardo, now: saved)
        #expect(status.maintenances.count == 1)
        let maintenance = try #require(status.nextMaintenance)
        // The comma is escaped in the file, and the times are Rome's.
        #expect(maintenance.title == "Scheduled Maintenance of Leonardo, December 15th")
        #expect(maintenance.start == date("2026-12-15T07:00:00Z"))
        #expect(maintenance.end == date("2026-12-15T16:00:00Z"))
        #expect(maintenance.url?.host() == "www.hpc.cineca.it")
        #expect(status.health == nil)
    }

    @Test func keepsMaintenanceInProgressAndDropsFinished() throws {
        let format = ICalendarFormat()
        let during = try format.parse(fixture("cineca-fallback"), for: leonardo, now: date("2026-12-15T10:00:00Z"))
        #expect(during.maintenances.count == 1)
        let after = try format.parse(fixture("cineca-fallback"), for: leonardo, now: date("2026-12-15T16:30:00Z"))
        #expect(after.maintenances.isEmpty)
    }

    @Test func readsUTCTimesWholeDaysAndTheCalendarsZone() throws {
        let utc = try maintenances("BEGIN:VEVENT\r\nSUMMARY:A\r\nDTSTART:20261220T070000Z\r\nEND:VEVENT")
        #expect(utc.map(\.start) == [date("2026-12-20T07:00:00Z")])
        #expect(utc.first?.end == nil)

        let day = try maintenances(
            "X-WR-TIMEZONE:Europe/Rome\r\nBEGIN:VEVENT\r\nSUMMARY:B\r\n"
                + "DTSTART;VALUE=DATE:20261220\r\nDTEND;VALUE=DATE:20261221\r\nEND:VEVENT")
        #expect(day.map(\.start) == [date("2026-12-19T23:00:00Z")])
        #expect(day.first?.end == date("2026-12-20T23:00:00Z"))
    }

    @Test func joinsFoldedLinesAndSkipsWhatIsNotTheEvents() throws {
        let found = try maintenances(
            "BEGIN:VEVENT\r\nSUMMARY:Maintenance of the\r\n  storage\\; all day\r\nDTSTART:20261220T070000Z\r\n"
                + "BEGIN:VALARM\r\nSUMMARY:Reminder\r\nEND:VALARM\r\nEND:VEVENT\r\n"
                + "BEGIN:VEVENT\r\nSUMMARY:Called off\r\nDTSTART:20261221T070000Z\r\nSTATUS:CANCELLED\r\nEND:VEVENT\r\n"
                + "BEGIN:VEVENT\r\nSUMMARY:No date\r\nEND:VEVENT")
        #expect(found.map(\.title) == ["Maintenance of the storage; all day"])
    }

    @Test func rejectsWhatIsNotACalendar() {
        let all = Cluster(name: "All", site: "any", match: [])
        #expect(throws: FeedError.self) {
            try ICalendarFormat().parse(Data("<html>Just a moment...</html>".utf8), for: all, now: saved)
        }
    }
}

@Suite struct FallbackTests {
    let leonardo = Cluster(name: "Leonardo", site: "cineca", match: ["Leonardo"])

    private func cineca() throws -> Site {
        try #require(Catalog.builtIn.site("cineca"))
    }

    @Test func theFallbackTellsWhatTheFeedTells() throws {
        let site = try cineca()
        let fromFeed = try site.format.parse(fixture("cineca"), for: leonardo, now: now)
        let fromFallback = try site.format.parse(fixture("cineca-fallback"), for: leonardo, now: now)
        #expect(fromFeed.maintenances.count == 1)
        #expect(fromFallback.maintenances.map(\.title) == fromFeed.maintenances.map(\.title))
        #expect(fromFallback.maintenances.map(\.start) == fromFeed.maintenances.map(\.start))
        #expect(fromFallback.maintenances.map(\.end) == fromFeed.maintenances.map(\.end))
    }

    @Test func whatNeitherFormatReadsFailsWithTheFeedsError() throws {
        let site = try cineca()
        #expect(throws: DecodingError.self) {
            try site.format.parse(Data("<html>Just a moment...</html>".utf8), for: leonardo, now: now)
        }
    }

    @Test func theFallbackIsRequestedOnlyWhenTheSiteAnswersBadly() async throws {
        let site = try cineca()
        let blocked = FeedError(message: "HTTP 403")
        #expect(site.fallbackRequests.count == 1)

        var asked: [URL] = []
        let good = try await FeedClient.documents(for: site) { url in
            asked.append(url)
            return Data(site.supplementRequests.contains(url) ? "supplement".utf8 : "feed".utf8)
        }
        #expect(good == [Data("feed".utf8), Data("supplement".utf8)])
        #expect(asked == site.requests + site.supplementRequests)

        asked = []
        let second = try await FeedClient.documents(for: site) { url in
            asked.append(url)
            if site.requests.contains(url) { throw blocked }
            return Data(site.supplementRequests.contains(url) ? "supplement".utf8 : "calendar".utf8)
        }
        #expect(second == [Data("calendar".utf8), Data("supplement".utf8)])
        #expect(asked == site.requests + site.fallbackRequests + site.supplementRequests)
    }

    @Test func theFeedsErrorIsReportedWhenTheFallbackFailsToo() async throws {
        let site = try cineca()
        await #expect(throws: FeedError(message: "HTTP 403")) {
            try await FeedClient.documents(for: site) { url in
                throw FeedError(message: site.requests.contains(url) ? "HTTP 403" : "HTTP 500")
            }
        }
    }

    @Test func noFallbackIsTriedWithoutANetworkOrWithoutOne() async throws {
        let site = try cineca()
        var asked: [URL] = []
        await #expect(throws: URLError.self) {
            try await FeedClient.documents(for: site) { url in
                asked.append(url)
                throw URLError(.notConnectedToInternet)
            }
        }
        #expect(asked == site.requests)

        let plain = try #require(Catalog.builtIn.site("jsc"))
        #expect(plain.fallbackRequests.isEmpty)
        await #expect(throws: FeedError(message: "HTTP 500")) {
            try await FeedClient.documents(for: plain) { _ in throw FeedError(message: "HTTP 500") }
        }
    }
}

@Suite struct WaldurFormatTests {
    /// When `eurohpc.json` was saved.
    let saved = date("2026-12-21T09:10:34Z")
    let format = WaldurFormat()
    let leonardo = Cluster(name: "Leonardo", site: "cineca", match: ["Leonardo"])
    let deucalion = Cluster(name: "Deucalion", site: "eurohpc", match: ["Deucalion"])

    private func parse(_ cluster: Cluster, now: Date? = nil) throws -> ClusterStatus {
        try format.parse(fixture("eurohpc"), for: cluster, now: now ?? saved)
    }

    private func announcement(
        uuid: String, name: String, state: String = "Scheduled", start: String, end: String? = nil,
        offerings: [String] = ["Leonardo BOOSTER"]
    ) -> String {
        let names = offerings.map { #"{"offering_name": "\#($0)"}"# }.joined(separator: ", ")
        let end = end.map { #""\#($0)""# } ?? "null"
        return #"""
            {"uuid": "\#(uuid)", "name": "\#(name)", "state": "\#(state)", "external_reference_url": "",
             "scheduled_start": "\#(start)", "scheduled_end": \#(end), "actual_start": null, "actual_end": null,
             "affected_offerings": [\#(names)]}
            """#
    }

    @Test func readsOnlyThisClustersAnnouncements() throws {
        let status = try parse(leonardo)
        #expect(status.maintenances.map(\.title) == ["Leonardo temporary suspension of access and production"])
        #expect(try parse(Cluster(name: "Pitagora", site: "cineca", match: ["Pitagora"])).maintenances.isEmpty)
        #expect(try parse(deucalion).maintenances.map(\.title) == ["Cooling system maintenance"])
    }

    @Test func readsTheValuesOfAnAnnouncement() throws {
        let window = try #require(parse(leonardo).nextMaintenance)
        #expect(window.start == date("2026-12-17T15:25:00Z"))
        #expect(window.end == date("2026-12-23T17:00:00Z"))
        #expect(
            window.url?.absoluteString
                == "https://www.hpc.cineca.it/newsletter/temporary-suspension-of-login-nodes-access-to-leonardo-and-pitagora-due-to-security-vulnerability/"
        )
    }

    @Test func oneWindowPerAnnouncementHoweverManyOfferingsMatch() throws {
        // The announcement lists "Deucalion GPU", "Deucalion CPU ARM" and "Deucalion CPU X86".
        let windows = try parse(deucalion).maintenances
        #expect(windows.count == 1)
        #expect(windows.first?.start == date("2026-12-21T08:00:00Z"))
        #expect(windows.first?.end == date("2026-12-24T18:00:00Z"))
        #expect(windows.first?.url == nil)
    }

    @Test func anAnnouncementWithoutOfferingsIsMatchedByItsTitle() throws {
        let lumi = Cluster(name: "LUMI", site: "eurohpc", match: ["LUMI"])
        let windows = try parse(lumi).maintenances
        #expect(
            windows.map(\.title) == [
                "LUMI access interruption 23–28 December", "LUMI software upgrade 2027.01.11 - .01.29",
            ])
        #expect(windows.first?.start == date("2026-12-23T14:00:00Z"))
        #expect(windows.first?.end == date("2026-12-28T06:00:00Z"))
        // Matched by the offerings it names, not by its title.
        let partitions = Cluster(name: "LUMI", site: "lumi", match: ["LUMI-C", "LUMI-G", "Login Nodes"])
        #expect(try parse(partitions).maintenances.map(\.title) == ["LUMI software upgrade 2027.01.11 - .01.29"])
    }

    @Test func aScheduledWindowThatIsOverIsDropped() throws {
        let lumi = Cluster(name: "LUMI", site: "eurohpc", match: ["LUMI"])
        let later = try parse(lumi, now: date("2026-12-28T07:00:00Z"))
        #expect(later.maintenances.map(\.title) == ["LUMI software upgrade 2027.01.11 - .01.29"])
    }

    @Test func aWindowInProgressIsKeptWhileItIsListed() throws {
        let during = try parse(leonardo, now: date("2026-12-22T12:00:00Z"))
        #expect(during.maintenances.first?.end == date("2026-12-23T17:00:00Z"))
        // Past its announced end it is still listed, so it still runs, until a time no one knows.
        let past = try parse(leonardo, now: date("2026-12-24T12:00:00Z"))
        #expect(past.maintenances.count == 1)
        #expect(past.maintenances.first?.start == date("2026-12-17T15:25:00Z"))
        #expect(past.maintenances.first?.end == nil)
    }

    @Test func anUnknownStateIsDropped() throws {
        let json =
            "[" + announcement(uuid: "a", name: "Done", state: "Completed", start: "2026-12-22T08:00:00+00:00")
            + ", " + announcement(uuid: "b", name: "Odd", state: "Postponed", start: "2026-12-22T08:00:00+00:00")
            + ", " + announcement(uuid: "c", name: "Kept", start: "2026-12-22T08:00:00+00:00") + "]"
        let status = try format.parse(Data(json.utf8), for: leonardo, now: saved)
        #expect(status.maintenances.map(\.title) == ["Kept"])
    }

    @Test func duplicatesAreDropped() throws {
        let json =
            "[" + announcement(uuid: "a", name: "Work", start: "2026-12-22T08:00:00+00:00")
            + ", " + announcement(uuid: "a", name: "Work again", start: "2026-12-23T08:00:00+00:00")
            + ", " + announcement(uuid: "b", name: "Work", start: "2026-12-22T08:00:00+00:00")
            + ", " + announcement(uuid: "c", name: "Work", start: "2026-12-24T08:00:00Z", end: "2026-12-24T10:00:00Z")
            + "]"
        let status = try format.parse(Data(json.utf8), for: leonardo, now: saved)
        #expect(status.maintenances.map(\.start) == [date("2026-12-22T08:00:00Z"), date("2026-12-24T08:00:00Z")])
        #expect(status.maintenances.last?.end == date("2026-12-24T10:00:00Z"))
    }

    @Test func detailsSayWhichOfferingsAreAffectedAndHow() throws {
        // Leonardo's is in progress: its offerings and their impact are told as health, so only
        // the description is left.
        let window = try #require(parse(leonardo).nextMaintenance)
        #expect(
            window.details
                == "Access suspended. Compute nodes and running jobs not affected. "
                + "It is possible to reach the data through the datamovers.")
        // Deucalion's is in progress too and describes nothing more.
        #expect(try parse(deucalion).nextMaintenance?.details == nil)
        // One that has not started names its offerings and their impact, those of the cluster
        // only, and offerings with the same impact share one line.
        let lumi = Cluster(name: "LUMI", site: "lumi", match: ["LUMI-C", "LUMI-G"])
        #expect(try parse(lumi).nextMaintenance?.details == "LUMI-C, LUMI-G: Full outage")
        let partition = Cluster(name: "LUMI", site: "lumi", match: ["LUMI-G"])
        #expect(try parse(partition).nextMaintenance?.details == "LUMI-G: Full outage")
    }

    @Test func aRunningAnnouncementWithSeveralImpactsStillNamesWhichIsWhich() throws {
        let json = #"""
            [{"uuid": "a", "name": "Work", "state": "In progress", "scheduled_start": "2026-12-20T08:00:00+00:00",
              "affected_offerings": [
                {"offering_name": "Leonardo BOOSTER", "impact_level_display": "Full outage", "impact_description": ""},
                {"offering_name": "Leonardo DCGP", "impact_level_display": "Partial outage",
                 "impact_description": "Login only."}
              ]},
             {"uuid": "b", "name": "Other work", "state": "In progress", "scheduled_start": "2026-12-20T09:00:00+00:00",
              "affected_offerings": [{"offering_name": "Leonardo BOOSTER", "impact_level_display": "No impact"}]}]
            """#
        let windows = try format.parse(Data(json.utf8), for: leonardo, now: saved).maintenances
        #expect(windows.first?.details == "Leonardo BOOSTER: Full outage\nLeonardo DCGP: Partial outage\nLogin only.")
        // "No impact" is no health, so nothing else on the card says it.
        #expect(windows.last?.details == "Leonardo BOOSTER: No impact")
    }

    @Test func offeringsWithDifferentImpactsAreGroupedApart() throws {
        let json = #"""
            [{"uuid": "a", "name": "Work", "state": "Scheduled", "scheduled_start": "2026-12-22T08:00:00+00:00",
              "affected_offerings": [
                {"offering_name": "Leonardo BOOSTER", "impact_level_display": "Full outage", "impact_description": ""},
                {"offering_name": "Leonardo DCGP", "impact_level_display": "Partial outage",
                 "impact_description": "Login only."},
                {"offering_name": "Leonardo LRD", "impact_level_display": "Full outage", "impact_description": null},
                {"offering_name": "Leonardo Storage"}
              ]}]
            """#
        let status = try format.parse(Data(json.utf8), for: leonardo, now: saved)
        #expect(
            status.maintenances.first?.details
                == "Leonardo BOOSTER, Leonardo LRD: Full outage\nLeonardo DCGP: Partial outage\nLogin only.\n"
                + "Leonardo Storage")
    }

    @Test func anAnnouncementMatchedByItsTitleHasNoDetails() throws {
        let lumi = Cluster(name: "LUMI", site: "eurohpc", match: ["LUMI"])
        let window = try #require(parse(lumi).nextMaintenance)
        #expect(window.title == "LUMI access interruption 23–28 December")
        #expect(window.details == nil)
    }

    @Test func aRunningAnnouncementIsTheHealthOfWhatItAffects() throws {
        let status = try parse(leonardo)
        #expect(
            status.services == [
                ServiceStatus(name: "Leonardo DCGP", health: .major),
                ServiceStatus(name: "Leonardo BOOSTER", health: .major),
            ])
        #expect(status.news.isEmpty)
        // Planned or not: Deucalion's cooling maintenance is a full outage while it runs.
        #expect(try parse(deucalion).health == .down)
    }

    @Test func anAnnouncementThatHasNotStartedIsNoHealth() throws {
        // LUMI-C and LUMI-G are a full outage from January on, and fine as far as the portal says until then.
        let lumi = try parse(Cluster(name: "LUMI", site: "lumi", match: ["LUMI-C", "LUMI-G"]))
        #expect(lumi.maintenances.map(\.title) == ["LUMI software upgrade 2027.01.11 - .01.29"])
        #expect(lumi.services.isEmpty)
        #expect(lumi.health == nil)
    }

    @Test func theImpactLevelIsTheHealthAndTheWorseOneWins() throws {
        func running(_ uuid: String, _ offerings: [(String, String?)]) -> String {
            let list = offerings.map { name, level in
                #"{"offering_name": "\#(name)", "impact_level_display": \#(level.map { #""\#($0)""# } ?? "null")}"#
            }
            return #"""
                {"uuid": "\#(uuid)", "name": "Work \#(uuid)", "state": "In progress",
                 "scheduled_start": "2026-12-2\#(uuid)T08:00:00+00:00", "affected_offerings": [\#(list.joined(separator: ", "))]}
                """#
        }
        let feed = Data(
            ("["
                + [
                    running("0", [("Leonardo BOOSTER", "Degraded performance"), ("Leonardo DCGP", "No impact")]),
                    running("1", [("Leonardo BOOSTER", "Full outage"), ("Leonardo Cloud", "Something new")]),
                    running("2", [("Leonardo BOOSTER", "Partial outage"), ("Leonardo Storage", nil)]),
                ].joined(separator: ",") + "]").utf8)
        let status = try format.parse(feed, for: leonardo, now: saved)
        #expect(status.maintenances.count == 3)
        // "No impact", an unknown level and a missing one are no health, never "operational".
        #expect(status.services == [ServiceStatus(name: "Leonardo BOOSTER", health: .down)])
    }
}

/// A site whose own feed can miss what the EuroHPC portal announces, as CINECA's calendar did
/// when the access to Leonardo was suspended.
@Suite struct SupplementTests {
    /// When `eurohpc.json` was saved.
    let saved = date("2026-12-21T09:10:34Z")
    let leonardo = Cluster(name: "Leonardo", site: "cineca", match: ["Leonardo"])
    let emptyCalendar = Data(#"{"events": []}"#.utf8)

    private func site(_ id: String) throws -> Site {
        try #require(Catalog.builtIn.site(id))
    }

    @Test func theSitesWhoseSystemsThePortalListsReadIt() throws {
        for id in ["cineca", "lumi", "jsc", "naiss"] {
            let site = try site(id)
            #expect(site.supplementRequests == (try self.site("eurohpc")).requests, "\(id)")
        }
        #expect(try site("eurohpc").supplementRequests.isEmpty)
        #expect(try site("gwdg").supplementRequests.isEmpty)
    }

    @Test func aMaintenanceTheCalendarMissesIsShown() throws {
        let site = try site("cineca")
        let status = try site.format.parse([emptyCalendar, fixture("eurohpc")], for: leonardo, now: saved)
        #expect(status.maintenances.map(\.title) == ["Leonardo temporary suspension of access and production"])
        #expect(status.isInMaintenance(at: saved))
        // The calendar tells no health, so the portal's is shown: access is suspended, a partial outage.
        #expect(status.health == .major)
        let pitagora = Cluster(name: "Pitagora", site: "cineca", match: ["Pitagora"])
        #expect(
            try site.format.parse([emptyCalendar, fixture("eurohpc")], for: pitagora, now: saved).maintenances.isEmpty)
        #expect(try site.format.parse([emptyCalendar, fixture("eurohpc")], for: pitagora, now: saved).health == nil)
    }

    @Test func aSiteThatTellsItsHealthKeepsIt() throws {
        // A portal announcement in progress with a full outage of LUMI-C, which LUMI's own feed has as it is.
        let portal = Data(
            #"""
            [{"uuid": "a", "name": "LUMI-C down", "state": "In progress", "scheduled_start": "2026-12-20T08:00:00+00:00",
              "affected_offerings": [{"offering_name": "LUMI-C", "impact_level_display": "Full outage"}]}]
            """#.utf8)
        let site = try site("lumi")
        let cluster = site.cluster(site.clusters[0])
        let own = try LUMIFormat().parse(siteFixtures(site), for: cluster, now: saved)
        let status = try site.format.parse(siteFixtures(site) + [portal], for: cluster, now: saved)
        #expect(!own.services.isEmpty)
        #expect(status.services == own.services)
        #expect(status.maintenances.map(\.title).contains("LUMI-C down"))
    }

    @Test func theSitesOwnWindowWinsOverTheSameOneAnnouncedAgain() throws {
        let site = try site("cineca")
        let calendar = Data(
            #"{"events": [{"title": "Leonardo maintenance", "utc_start_date": "2026-12-22 08:00:00", "utc_end_date": "2026-12-22 16:00:00"}]}"#
                .utf8)
        let portal = Data(
            #"""
            [{"uuid": "a", "name": "Leonardo maintenance (EuroHPC)", "state": "Scheduled", "scheduled_start": "2026-12-22T08:30:00+00:00",
              "scheduled_end": "2026-12-22T16:00:00+00:00", "affected_offerings": [{"offering_name": "Leonardo BOOSTER"}]},
             {"uuid": "b", "name": "Leonardo cooling", "state": "Scheduled", "scheduled_start": "2026-12-20T08:00:00+00:00",
              "scheduled_end": "2026-12-26T16:00:00+00:00", "affected_offerings": [{"offering_name": "Leonardo DCGP"}]}]
            """#.utf8)
        let status = try site.format.parse([calendar, portal], for: leonardo, now: saved)
        #expect(status.maintenances.map(\.title) == ["Leonardo cooling", "Leonardo maintenance"])
    }

    @Test func aSupplementThatCannotBeReadIsPassedOver() throws {
        let site = try site("cineca")
        let alone = try site.format.parse([fixture("cineca")], for: leonardo, now: now)
        for supplement in [Data(), Data("<html>Bad gateway</html>".utf8)] {
            #expect(try site.format.parse([fixture("cineca"), supplement], for: leonardo, now: now) == alone)
        }
        #expect(alone.maintenances.count == 1)
    }

    @Test func theSitesOwnFeedIsWhatFails() throws {
        let site = try site("cineca")
        #expect(throws: DecodingError.self) {
            try site.format.parse(
                [Data("<html>Just a moment...</html>".utf8), fixture("eurohpc")], for: leonardo, now: saved)
        }
    }

    @Test func healthAndNewsAreTheSitesOwn() throws {
        let site = try site("lumi")
        let cluster = site.cluster(site.clusters[0])
        let own = try LUMIFormat().parse(siteFixtures(site), for: cluster, now: saved)
        let status = try site.format.parse(siteFixtures(site) + [fixture("eurohpc")], for: cluster, now: saved)
        #expect(status.services == own.services)
        #expect(status.news == own.news)
        #expect(status.maintenances.map(\.title).contains("LUMI software upgrade 2027.01.11 - .01.29"))
        #expect(site.format.summary == LUMIFormat().summary)
        #expect(site.format.emptyText == LUMIFormat().emptyText)
    }
}

@Suite struct SupplementRequestTests {
    private func site(_ id: String) throws -> Site {
        try #require(Catalog.builtIn.site(id))
    }

    /// The URLs asked for, in order, by requests that may run at the same time.
    private actor Asked {
        var urls: [URL] = []
        func add(_ url: URL) { urls.append(url) }
    }

    @Test func aSupplementThatFailsLeavesEmptyDocuments() async throws {
        let site = try site("cineca")
        let documents = try await FeedClient.documents(for: site) { url in
            if site.supplementRequests.contains(url) { throw FeedError(message: "HTTP 502") }
            return Data("feed".utf8)
        }
        #expect(documents == [Data("feed".utf8), Data()])
    }

    @Test func theSupplementFollowsTheFallback() async throws {
        let site = try site("cineca")
        var asked: [URL] = []
        let documents = try await FeedClient.documents(for: site) { url in
            asked.append(url)
            if site.requests.contains(url) { throw FeedError(message: "HTTP 403") }
            return Data(site.supplementRequests.contains(url) ? "supplement".utf8 : "calendar".utf8)
        }
        #expect(documents == [Data("calendar".utf8), Data("supplement".utf8)])
        #expect(asked == site.requests + site.fallbackRequests + site.supplementRequests)
    }

    @Test func noSupplementIsRequestedForASiteThatFails() async throws {
        let site = try site("cineca")
        var asked: [URL] = []
        await #expect(throws: FeedError(message: "HTTP 403")) {
            try await FeedClient.documents(for: site) { url in
                asked.append(url)
                throw FeedError(message: "HTTP 403")
            }
        }
        #expect(asked == site.requests + site.fallbackRequests)

        let plain = try self.site("jsc")
        asked = []
        await #expect(throws: FeedError(message: "HTTP 500")) {
            try await FeedClient.documents(for: plain) { url in
                asked.append(url)
                throw FeedError(message: "HTTP 500")
            }
        }
        #expect(asked == plain.requests)
    }

    @Test func sitesSharingAURLInOneRefreshRequestItOnce() async throws {
        let shared = SharedRequests()
        let asked = Asked()
        let start = date("2026-12-21T09:10:00Z")
        let get: @Sendable (URL) async throws -> Data = { url in
            await asked.add(url)
            return Data(url.absoluteString.utf8)
        }
        let sites = try ["cineca", "lumi", "eurohpc"].map { try site($0) }
        for (offset, site) in sites.enumerated() {
            let now = start.addingTimeInterval(Double(offset) * 5)
            let documents = try await FeedClient.documents(for: site) { url in
                try await shared.data(for: url, now: now, get: get)
            }
            #expect(documents.last == Data(Site.euroHPCFeed.utf8))
        }
        let portal = try #require(URL(string: Site.euroHPCFeed))
        #expect(await asked.urls.filter { $0 == portal }.count == 1)
        #expect(await asked.urls.count == 1 + sites[0].requests.count + sites[1].requests.count)

        // The next refresh of a site is at least 30 seconds later, and reads the portal again.
        _ = try await shared.data(for: portal, now: start.addingTimeInterval(SharedRequests.lifetime), get: get)
        #expect(await asked.urls.filter { $0 == portal }.count == 2)
        #expect(SharedRequests.lifetime < RefreshPolicy().manualMinimum)
        #expect(SharedRequests.lifetime < 30)
    }

    @Test func requestsMadeAtTheSameTimeAreSharedAndSoIsAFailure() async throws {
        let shared = SharedRequests()
        let asked = Asked()
        let now = date("2026-12-21T09:10:00Z")
        let portal = try #require(URL(string: Site.euroHPCFeed))
        let get: @Sendable (URL) async throws -> Data = { url in
            await asked.add(url)
            try await Task.sleep(for: .milliseconds(50))
            throw FeedError(message: "HTTP 502")
        }
        async let first = try? shared.data(for: portal, now: now, get: get)
        async let second = try? shared.data(for: portal, now: now, get: get)
        let answers = await [first, second]
        #expect(answers == [nil, nil])
        #expect(await asked.urls == [portal])
    }
}

@Suite struct RefreshPolicyTests {
    let policy = RefreshPolicy(interval: 900, manualMinimum: 120, maxBackoff: 7200)

    @Test func firstFetchIsAlwaysAllowed() {
        #expect(policy.shouldFetch(lastAttempt: nil, failures: 0, manual: false, now: now))
    }

    @Test func automaticRefreshWaitsForTheInterval() {
        #expect(!policy.shouldFetch(lastAttempt: now.addingTimeInterval(-899), failures: 0, manual: false, now: now))
        #expect(policy.shouldFetch(lastAttempt: now.addingTimeInterval(-900), failures: 0, manual: false, now: now))
    }

    @Test func manualRefreshIsRateLimitedToo() {
        #expect(!policy.shouldFetch(lastAttempt: now.addingTimeInterval(-60), failures: 0, manual: true, now: now))
        #expect(policy.shouldFetch(lastAttempt: now.addingTimeInterval(-120), failures: 0, manual: true, now: now))
    }

    @Test func failuresBackOffExponentiallyUpToTheCap() {
        #expect(policy.wait(failures: 0, manual: false) == 900)
        #expect(policy.wait(failures: 1, manual: false) == 1800)
        #expect(policy.wait(failures: 2, manual: false) == 3600)
        #expect(policy.wait(failures: 3, manual: false) == 7200)
        #expect(policy.wait(failures: 50, manual: false) == 7200)
    }
}

@Suite struct RefreshFeedbackTests {
    let policy = RefreshPolicy(interval: 900, manualMinimum: 120, maxBackoff: 7200)
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aManualRefreshIsAllowedAgainAfterTheManualMinimum() {
        #expect(policy.nextManualRefresh(after: nil, now: now) == nil)
        let justNow = now.addingTimeInterval(-30)
        #expect(policy.nextManualRefresh(after: justNow, now: now) == now.addingTimeInterval(90))
        #expect(policy.nextManualRefresh(after: now.addingTimeInterval(-120), now: now) == nil)
    }

    @Test func aStatusIsOutdatedAfterTwoIntervals() {
        #expect(!policy.isOutdated(now.addingTimeInterval(-1800), now: now))
        #expect(policy.isOutdated(now.addingTimeInterval(-1801), now: now))
    }
}

@Suite struct SSHConfigTests {
    @Test func listsTheAliasesOfHostLines() {
        let text = """
            # Clusters
            Host jupiter
                HostName login.jupiter.example.org
                User me
            host leonardo lumi
            Host=booster
            Host = "quoted"   # a comment
            Match host other
            """
        #expect(SSHConfig.hosts(in: text) == ["jupiter", "leonardo", "lumi", "booster", "quoted"])
    }

    @Test func leavesOutPatternsAndRepeats() {
        let text = """
            Host *
            Host *.example.org !bastion lab
            Host node?? lab
            Host -oProxyCommand=evil ok
            """
        #expect(SSHConfig.hosts(in: text) == ["lab", "ok"])
    }

    @Test func followsIncludesInTheOrderSSHReadsThem() {
        let files = [
            "/home/.ssh/config": "Host first\nInclude config.d/* ~/extra /etc/ssh/more\nHost last\n",
            "/home/.ssh/config.d/a": "Host a\n",
            "/home/.ssh/config.d/b": "Host b first\n",
            "/home/extra": "Host extra\n",
            "/etc/ssh/more": "Host more\n",
        ]
        let hosts = SSHConfig.hosts(at: "/home/.ssh/config", home: "/home") {
            files[$0]
        } expand: { pattern in
            pattern.hasSuffix("/*") ? files.keys.filter { $0.hasPrefix(pattern.dropLast()) }.sorted() : [pattern]
        }
        #expect(hosts == ["first", "a", "b", "extra", "more", "last"])
    }

    @Test func aFileThatIncludesItselfOrIsMissingIsNoProblem() {
        let files = ["/home/.ssh/config": "Include config missing\nHost only\n"]
        let hosts = SSHConfig.hosts(at: "/home/.ssh/config", home: "/home") {
            files[$0]
        } expand: {
            [$0]
        }
        #expect(hosts == ["only"])
        #expect(
            SSHConfig.hosts(at: "/nowhere", home: "/home") { _ in
                nil
            } expand: {
                [$0]
            }.isEmpty)
    }

    @Test func readsTheUsersOwnFile() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "hpcbar-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appending(path: ".ssh/config.d")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("Include config.d/*.conf\nHost main\n".utf8).write(to: home.appending(path: ".ssh/config"))
        try Data("Host included\n".utf8).write(to: folder.appending(path: "one.conf"))
        try Data("Host ignored\n".utf8).write(to: folder.appending(path: "two.txt"))
        #expect(SSHConfig.userHosts(home: home) == ["included", "main"])
        #expect(SSHConfig.userHosts(home: home.appending(path: "none")).isEmpty)
    }
}

@Suite struct CertificateTests {
    let utc = TimeZone(identifier: "UTC")!

    @Test func parsesExpiry() {
        let output = """
            /tmp/id-cert.pub:
                    Type: ssh-ed25519-cert-v01@openssh.com user certificate
                    Valid: from 2026-11-27T09:12:00 to 2026-11-27T21:13:00
                    Principals:
            """
        #expect(CertificateInspector.parseValidity(output, timeZone: utc) == .until(date("2026-11-27T21:13:00Z")))
    }

    @Test func parsesForever() {
        #expect(CertificateInspector.parseValidity("        Valid: forever\n", timeZone: utc) == .forever)
    }

    @Test func rejectsUnrelatedOutput() {
        #expect(CertificateInspector.parseValidity("not a certificate", timeZone: utc) == nil)
    }

    @Test func missingFileHasNoValidity() {
        #expect(CertificateInspector.validity(ofCertificateAt: "/nonexistent/id-cert.pub") == nil)
    }

    @Test func aFileHasAFingerprintThatFollowsItsContent() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "hpcbar-cert-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(CertificateInspector.fingerprint(of: file.path) == "missing")
        try Data("one".utf8).write(to: file)
        let first = CertificateInspector.fingerprint(of: file.path)
        #expect(first != "missing")
        #expect(CertificateInspector.fingerprint(of: file.path) == first)
        try Data("renewed".utf8).write(to: file)
        #expect(CertificateInspector.fingerprint(of: file.path) != first)
    }

    @Test func anAgentHasNoFingerprint() {
        #expect(CertificateInspector.fingerprint(of: "agent:cineca") == nil)
    }

    @Test func aFileIsInspectedAgainOnlyWhenItChanges() {
        let start = date("2026-11-27T09:00:00Z")
        var cache = CertificateCache()
        #expect(cache.needsCheck("cert", fingerprint: "a", now: start, maxAge: 300))
        cache.record(.forever, for: "cert", fingerprint: "a", now: start)
        #expect(cache.validity(of: "cert") == .forever)
        // Unchanged a day later: no reason to run a tool.
        #expect(!cache.needsCheck("cert", fingerprint: "a", now: start.addingTimeInterval(86400), maxAge: 300))
        #expect(cache.needsCheck("cert", fingerprint: "b", now: start, maxAge: 300))
    }

    @Test func anAgentIsAskedAgainOnceTheAnswerIsOld() {
        let start = date("2026-11-27T09:00:00Z")
        var cache = CertificateCache()
        cache.record(nil, for: "agent:", fingerprint: nil, now: start)
        #expect(!cache.needsCheck("agent:", fingerprint: nil, now: start.addingTimeInterval(299), maxAge: 300))
        #expect(cache.needsCheck("agent:", fingerprint: nil, now: start.addingTimeInterval(300), maxAge: 300))
        // The clock was set back.
        #expect(cache.needsCheck("agent:", fingerprint: nil, now: start.addingTimeInterval(-10), maxAge: 300))
        cache.keep(only: [])
        #expect(cache.needsCheck("agent:", fingerprint: nil, now: start, maxAge: 300))
    }
}

@Suite struct StorageTests {
    @Test func writesDefaultsOnFirstRunAndRoundTripsCache() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "hpcbar-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = Storage(directory: directory)

        #expect(try storage.loadClusters() == Cluster.defaults)
        #expect(storage.loadCache() == Cache())

        var cache = Cache()
        cache.statuses["Leonardo"] = try CinecaFormat().parse(
            fixture("cineca"), for: Cluster.defaults[2], now: now
        )
        cache.lastAttempt["cineca"] = now
        try storage.saveCache(cache)
        #expect(storage.loadCache() == cache)
    }
}

@Suite struct StatusDiffTests {
    let cluster = Cluster(name: "JUPITER", site: "jsc", match: ["JUPITER"])
    let maintenance = Maintenance(title: "Cluster maintenance", start: now.addingTimeInterval(86400))

    private func status(_ health: Health?, maintenances: [Maintenance] = [], news: [NewsItem] = []) -> ClusterStatus {
        ClusterStatus(
            services: health.map { [ServiceStatus(name: "JUPITER Cluster", health: $0)] } ?? [],
            maintenances: maintenances, news: news, fetchedAt: now
        )
    }

    @Test func firstStatusIsSilent() {
        #expect(StatusDiff.events(for: cluster, from: nil, to: status(.down, maintenances: [maintenance])).isEmpty)
    }

    @Test func unchangedStatusIsSilent() {
        let same = status(.major, maintenances: [maintenance])
        #expect(StatusDiff.events(for: cluster, from: same, to: same).isEmpty)
    }

    @Test func worseningAndRecoveryAreReported() {
        let worse = StatusDiff.events(for: cluster, from: status(.ok), to: status(.major))
        #expect(worse.map(\.kind) == [.healthWorsened])
        #expect(worse.first?.body == "JUPITER Cluster")
        #expect(
            StatusDiff.events(for: cluster, from: status(.major), to: status(.ok)).map(\.kind) == [.healthRecovered])
        // Improving without being fully operational is not a recovery.
        #expect(StatusDiff.events(for: cluster, from: status(.down), to: status(.degraded)).isEmpty)
    }

    @Test func newMaintenanceAndNewsAreReportedOnce() {
        let item = NewsItem(title: "Login nodes rebooted", body: "Details", date: now)
        let events = StatusDiff.events(
            for: cluster, from: status(.ok), to: status(.ok, maintenances: [maintenance], news: [item]))
        #expect(events.map(\.kind) == [.maintenanceScheduled, .announcement])
        #expect(events.allSatisfy { $0.cluster == "JUPITER" })
    }

    @Test func certificateWarningOnlyInsideLeadTime() {
        func event(minutesLeft: Double) -> NotificationEvent? {
            StatusDiff.certificateEvent(
                cluster: "JUPITER", validity: .until(now.addingTimeInterval(minutesLeft * 60)), now: now, leadTime: 3600
            )
        }
        #expect(event(minutesLeft: 61) == nil)
        #expect(event(minutesLeft: 30)?.kind == .certificateExpiring)
        #expect(event(minutesLeft: -5) == nil)
        #expect(StatusDiff.certificateEvent(cluster: "JUPITER", validity: .forever, now: now, leadTime: 3600) == nil)
    }
}

@Suite struct PreferencesTests {
    let event = NotificationEvent(kind: .announcement, cluster: "Arrhenius", title: "News")

    @Test func notificationFiltering() {
        var preferences = NotificationPreferences()
        #expect(!preferences.allows(event))
        preferences.enabled = true
        #expect(preferences.allows(event))
        preferences.disabledKinds = [.announcement]
        #expect(!preferences.allows(event))
        preferences.disabledKinds = []
        preferences.mutedClusters = ["Arrhenius"]
        #expect(!preferences.allows(event))
        #expect(preferences.allows(NotificationEvent(kind: .announcement, cluster: "JUPITER", title: "News")))
        preferences.mutedClusters = []
        preferences.enabled = false
        #expect(!preferences.allows(event))
    }

    /// What a new user gets. Notifications stay off so that macOS asks for permission only
    /// when the user switches them on.
    @Test func defaults() {
        let preferences = Preferences()
        #expect(preferences.refreshMinutes == 30)
        #expect(!preferences.menuBar.colored)
        #expect(!preferences.notifications.enabled)
        #expect(preferences.notifications.certificateWarningMinutes == 0)
    }

    @Test func storageIsNewUntilTheClusterListIsWritten() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "hpcbar-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = Storage(directory: directory)
        #expect(storage.isNew)
        _ = try storage.loadClusters()
        #expect(!storage.isNew)
    }

    @Test func missingKeysFallBackToDefaults() throws {
        let decoded = try JSONDecoder().decode(Preferences.self, from: Data(#"{"showServices": false}"#.utf8))
        var expected = Preferences()
        expected.showServices = false
        #expect(decoded == expected)
    }

    @Test func refreshIntervalCannotBeEditedBelowTheMinimum() throws {
        let decoded = try JSONDecoder().decode(Preferences.self, from: Data(#"{"refreshMinutes": 1}"#.utf8))
        #expect(decoded.refreshMinutes == 10)
        #expect(decoded.refreshPolicy.interval == 600)
    }

    @Test func storageRoundTripsPreferencesAndClusters() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "hpcbar-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = Storage(directory: directory)
        #expect(storage.loadPreferences() == Preferences())

        var preferences = Preferences()
        preferences.refreshMinutes = 15
        preferences.notifications.disabledKinds = [.healthRecovered]
        preferences.notifications.mutedClusters = ["Leonardo"]
        try storage.savePreferences(preferences)
        #expect(storage.loadPreferences() == preferences)

        let clusters = [Cluster(name: "JUWELS", site: "jsc", match: ["JUWELS"], certificate: "~/.ssh/id-cert.pub")]
        try storage.saveClusters(clusters)
        #expect(try storage.loadClusters() == clusters)
    }
}

@Suite struct ClusterCodingTests {
    @Test func clustersWithoutTheFlagAreShown() throws {
        let json = #"[{"name": "JUPITER", "site": "jsc", "match": ["JUPITER"]}]"#
        let clusters = try JSONDecoder().decode([Cluster].self, from: Data(json.utf8))
        #expect(clusters.map(\.isEnabled) == [true])
    }

    @Test func hiddenFlagRoundTrips() throws {
        let hidden = Cluster(name: "JUWELS", site: "jsc", match: ["JUWELS"], isEnabled: false)
        let data = try JSONEncoder().encode(hidden)
        #expect(String(decoding: data, as: UTF8.self).contains(#""enabled":false"#))
        #expect(try JSONDecoder().decode(Cluster.self, from: data) == hidden)
    }
}

@Suite struct SlurmTests {
    let utc = TimeZone(identifier: "UTC")!
    // Sample in the format HPCBar asks squeue for, wrapped in what a login profile might print.
    let output = """
        Welcome to the login node. Disk quota: 12% used.

        @@HPCBAR-BEGIN@@
        812345|PENDING|gpu|2-00:00:00|2026-11-27T18:30:00|Priority|sweep|lr=1e-4
        812300|RUNNING|booster|1-02:03:04|2026-11-27T08:00:00|None|train-large
        812301_[4-9]|PENDING|booster|12:00:00|N/A|JobArrayTaskLimit|array
        812299|RUNNING|devel|0:30|2026-11-27T11:59:00|None|debug
        812200|SUSPENDED|batch|5:00:00|2026-11-27T07:00:00|None|paused
        @@HPCBAR-END@@
        """

    @Test func parsesJobsAndIgnoresLoginNoise() throws {
        let jobs = try Slurm.parseJobs(output, now: now, timeZone: utc)
        #expect(jobs.map(\.id) == ["812299", "812300", "812345", "812301_[4-9]", "812200"])
        #expect(JobSnapshot(jobs: jobs, fetchedAt: now).running == 2)
        #expect(JobSnapshot(jobs: jobs, fetchedAt: now).pending == 2)
    }

    @Test func runningJobsGetAnEndTime() throws {
        let jobs = try Slurm.parseJobs(output, now: now, timeZone: utc)
        #expect(jobs[0].end == now.addingTimeInterval(30))
        #expect(jobs[1].end == now.addingTimeInterval(86400 + 2 * 3600 + 3 * 60 + 4))
        #expect(jobs[1].name == "train-large")
    }

    @Test func pendingJobsGetStartAndReason() throws {
        let jobs = try Slurm.parseJobs(output, now: now, timeZone: utc)
        #expect(jobs[2].start == date("2026-11-27T18:30:00Z"))
        #expect(jobs[2].reason == "Priority")
        #expect(jobs[2].name == "sweep|lr=1e-4")  // job names may contain the separator
        #expect(jobs[3].start == nil)
        #expect(jobs[3].reason == "JobArrayTaskLimit")
    }

    @Test func noJobsIsAnEmptyList() throws {
        #expect(try Slurm.parseJobs("@@HPCBAR-BEGIN@@\n@@HPCBAR-END@@\n", now: now).isEmpty)
    }

    @Test func missingEndMarkerMeansSqueueFailed() {
        #expect(throws: SSHError.self) {
            try Slurm.parseJobs("@@HPCBAR-BEGIN@@\n1|RUNNING|a|1:00|N/A|None|x\n", now: now)
        }
        #expect(throws: SSHError.self) { try Slurm.parseJobs("", now: now) }
    }

    @Test(arguments: [("1-02:03:04", 93784.0), ("02:03:04", 7384.0), ("03:04", 184.0), ("0:30", 30.0)])
    func parsesDurations(text: String, seconds: Double) {
        #expect(Slurm.parseDuration(text) == seconds)
    }

    @Test(arguments: ["UNLIMITED", "INVALID", "N/A", "", "1:2:3:4"])
    func rejectsNonDurations(text: String) {
        #expect(Slurm.parseDuration(text) == nil)
    }
}

@Suite struct SSHAccessTests {
    private func access(hoursLeft: Double?) -> SSHAccess {
        SSHAccess.evaluate(
            certificateConfigured: true, validity: hoursLeft.map { .until(now.addingTimeInterval($0 * 3600)) }, now: now
        )
    }

    @Test func allowedOnlyWellBeforeTheRenewalWindow() {
        #expect(access(hoursLeft: 8) == .allowed)
        #expect(access(hoursLeft: 2.25) == .allowed)
        // A login helper renews below 2 hours; HPCBar must already have stopped by then.
        #expect(access(hoursLeft: 2.1) != .allowed)
        #expect(access(hoursLeft: 0.5) != .allowed)
        #expect(access(hoursLeft: -1) != .allowed)
        #expect(access(hoursLeft: nil) != .allowed)
    }

    @Test func certificatesThatNeverExpireAndPlainKeysAreAllowed() {
        #expect(SSHAccess.evaluate(certificateConfigured: true, validity: .forever, now: now) == .allowed)
        #expect(SSHAccess.evaluate(certificateConfigured: false, validity: nil, now: now) == .allowed)
    }

    @Test(arguments: ["jupiter", "login.jupiter.fz-juelich.de", "me@leonardo", "host_1"])
    func acceptsPlainHosts(host: String) {
        #expect(SSH.isValidHost(host))
    }

    @Test(arguments: ["", "-oProxyCommand=evil", "host; rm -rf ~", "a b", "$(id)", "host\nother"])
    func rejectsOptionsAndShellSyntax(host: String) {
        #expect(!SSH.isValidHost(host))
        #expect(throws: SSHError.self) { try SSH.run(host: host, command: "true") }
    }
}

@Suite struct AgentCertificateTests {
    let utc = TimeZone(identifier: "UTC")!

    @Test func picksOnlyCertificatesFromTheAgentListing() {
        let listing = """
            ssh-ed25519 AAAAC3Nza plain-key
            ssh-ed25519-cert-v01@openssh.com AAAAIHNza user@example.org
            ecdsa-sha2-nistp256-cert-v01@openssh.com AAAAKGVjZ other
            The agent has no identities.
            """
        #expect(CertificateInspector.certificateLines(inAgentListing: listing).count == 2)
    }

    @Test func choosesTheLongestLivedMatchingCertificate() {
        let cineca =
            "Key ID: \"user@example.org\"\n Signing CA: step-ca cineca\n Valid: from 2026-11-27T08:00:00 to 2026-11-27T20:00:00"
        let stale =
            "Key ID: \"user@example.org\"\n Signing CA: step-ca cineca\n Valid: from 2026-11-26T08:00:00 to 2026-11-26T20:00:00"
        let other = "Key ID: \"someone\"\n Valid: from 2026-11-27T08:00:00 to 2026-11-28T23:00:00"
        let all = [stale, cineca, other]
        #expect(
            CertificateInspector.bestValidity(amongDescriptions: all, matching: "CINECA")
                == CertificateInspector.parseValidity(cineca))
        #expect(
            CertificateInspector.bestValidity(amongDescriptions: all, matching: "")
                == CertificateInspector.parseValidity(other))
        #expect(CertificateInspector.bestValidity(amongDescriptions: all, matching: "lumi") == nil)
    }
}

@Suite struct CacheCodingTests {
    @Test func cachesFromOlderVersionsStillLoad() throws {
        let old = #"{"statuses": {}, "lastAttempt": {"jsc": "2026-11-27T12:00:00Z"}}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let cache = try decoder.decode(Cache.self, from: Data(old.utf8))
        #expect(cache.lastAttempt["jsc"] == now)
        #expect(cache.jobs.isEmpty)
    }

    @Test func aClusterWithoutASiteIsJobsOnly() throws {
        let json = #"[{"name": "Lab", "sshHost": "lab"}]"#
        let clusters = try JSONDecoder().decode([Cluster].self, from: Data(json.utf8))
        #expect(clusters == [Cluster(name: "Lab", site: nil, match: [], sshHost: "lab")])
        #expect(Catalog.builtIn.site(clusters[0].site) == nil)
    }

    @Test func aSiteMissingFromTheCatalogStillLoads() throws {
        let json = #"[{"name": "Old", "site": "gone", "match": ["Old"]}]"#
        let clusters = try JSONDecoder().decode([Cluster].self, from: Data(json.utf8))
        #expect(clusters.first?.site == "gone")
        #expect(Catalog.builtIn.site("gone") == nil)
    }

    @Test func sshHostRoundTrips() throws {
        let cluster = Cluster(
            name: "JUPITER", site: "jsc", match: ["JUPITER"], certificate: "agent:cineca", sshHost: "jupiter")
        #expect(try JSONDecoder().decode(Cluster.self, from: JSONEncoder().encode(cluster)) == cluster)
    }
}

@Suite struct JobPreferencesTests {
    @Test func defaultsAreTheOriginalFixedLimits() {
        let preferences = Preferences()
        #expect(preferences.jobsPolicy == RefreshPolicy(interval: 600, manualMinimum: 120, maxBackoff: 3600))
        #expect(preferences.refreshPolicy == RefreshPolicy(interval: 1800, manualMinimum: 120, maxBackoff: 7200))
        #expect(preferences.jobs.certificateMargin == SSHAccess.minimumCertificateLifetime)
        #expect(preferences.jobs.listedJobs == 4)
        #expect(preferences.jobs.connectTimeoutSeconds == 10)
    }

    @Test func settingsFromBeforeJobsExistedStillLoad() throws {
        let decoded = try JSONDecoder().decode(Preferences.self, from: Data(#"{"refreshMinutes": 30}"#.utf8))
        #expect(decoded.jobs == JobPreferences())
        #expect(decoded.manualRefreshSeconds == 120)
    }

    @Test func handEditsAreClampedToTheOfferedRange() throws {
        let json =
            #"{"manualRefreshSeconds": 1, "jobs": {"checkMinutes": 0, "certificateMarginMinutes": -5, "listedJobs": 500, "connectTimeoutSeconds": 900}}"#
        let decoded = try JSONDecoder().decode(Preferences.self, from: Data(json.utf8))
        #expect(decoded.manualRefreshSeconds == 30)
        #expect(decoded.jobs.checkMinutes == 2)
        #expect(decoded.jobs.certificateMarginMinutes == 0)
        #expect(decoded.jobs.listedJobs == 20)
        #expect(decoded.jobs.connectTimeoutSeconds == 30)
    }

    @Test func aZeroMarginStillRefusesExpiredCertificates() {
        func access(minutesLeft: Double) -> SSHAccess {
            SSHAccess.evaluate(
                certificateConfigured: true, validity: .until(now.addingTimeInterval(minutesLeft * 60)), now: now,
                minimumLifetime: 0
            )
        }
        #expect(access(minutesLeft: 5) == .allowed)
        #expect(access(minutesLeft: -5) != .allowed)
        #expect(access(minutesLeft: 0) != .allowed)
    }
}

@Suite struct MenuBarStateTests {
    private func status(_ health: Health?, maintenance: (start: TimeInterval, end: TimeInterval?)? = nil)
        -> ClusterStatus
    {
        ClusterStatus(
            services: health.map { [ServiceStatus(name: "Cluster", health: $0)] } ?? [],
            maintenances: maintenance.map {
                [
                    Maintenance(
                        title: "Maintenance", start: now.addingTimeInterval($0.start),
                        end: $0.end.map(now.addingTimeInterval))
                ]
            } ?? [],
            fetchedAt: now
        )
    }

    private func state(_ statuses: [ClusterStatus], paused: Bool = false) -> MenuBarState {
        MenuBarState.summarize(statuses, paused: paused, now: now)
    }

    @Test func worstHealthWins() {
        #expect(state([status(.ok), status(.major), status(.degraded)]) == .major)
        #expect(state([status(.ok), status(nil)]) == .ok)
        #expect(state([status(.down)], paused: true) == .paused)
    }

    @Test func noHealthIsNotReportedAsOperational() {
        #expect(state([]) == .unknown)
        #expect(state([status(nil)]) == .unknown)
    }

    @Test func runningMaintenanceOutranksOperationalOnly() {
        let running = (start: -3600.0, end: 3600.0 as TimeInterval?)
        #expect(state([status(nil, maintenance: running)]) == .maintenance)
        #expect(state([status(.ok, maintenance: running)]) == .maintenance)
        #expect(state([status(.degraded, maintenance: running)]) == .degraded)
    }

    @Test func maintenanceCountsOnlyWhileItRuns() {
        #expect(state([status(.ok, maintenance: (start: 3600, end: 7200))]) == .ok)
        #expect(state([status(.ok, maintenance: (start: -7200, end: -3600))]) == .ok)
        // Without a published end there is no telling when it is over.
        #expect(state([status(.ok, maintenance: (start: -3600, end: nil))]) == .ok)
    }
}

@Suite struct MenuBarTextTests {
    private let values = MenuBarValues(
        state: .major, clusters: 3, problems: 2, worst: "JUWELS", running: 3, pending: 2,
        certificate: .until(now.addingTimeInterval(100 * 60))
    )

    private func text(_ kind: MenuBarPreferences.Text, _ values: MenuBarValues) -> String {
        var preferences = MenuBarPreferences()
        preferences.text = kind
        return MenuBarText.text(for: preferences, values: values, now: now)
    }

    @Test func presets() {
        #expect(text(.none, values) == "")
        #expect(text(.problems, values) == "2")
        #expect(text(.certificate, values) == "1h 40m")
        #expect(text(.jobs, values) == "3R 2PD")
        #expect(text(.custom, values) == "3 running · 2 queued")
    }

    @Test func presetsStayEmptyWithNothingToReport() {
        let quiet = MenuBarValues(state: .ok, clusters: 1, certificate: .forever)
        #expect(text(.problems, quiet) == "")
        #expect(text(.certificate, quiet) == "")
        #expect(text(.jobs, quiet) == "")
    }

    @Test func templateTokens() {
        let rendered = MenuBarText.render("{worst}: {status} ({problems}/{clusters}) {cert}", values: values, now: now)
        #expect(rendered == "JUWELS: Major incident (2/3) 1h 40m")
        #expect(
            MenuBarText.render("{running}/{pending} {worst} {cert}", values: MenuBarValues(), now: now) == "–/– – –")
        #expect(MenuBarText.render("{runing} jobs", values: values, now: now) == "{runing} jobs")
    }

    @Test func templateIsOneShortLine() {
        let long = String(repeating: "{status} ", count: 10)
        let rendered = MenuBarText.render(long, values: values, now: now)
        #expect(rendered.count <= MenuBarPreferences.maxTextLength)
        #expect(rendered.hasSuffix("…"))
        #expect(MenuBarText.render(" a\nb ", values: values, now: now) == "a b")
    }

    @Test func certificateDurations() {
        func left(_ minutes: Double) -> String? {
            MenuBarText.certificate(.until(now.addingTimeInterval(minutes * 60)), now: now)
        }
        #expect(left(25) == "25m")
        #expect(left(51 * 60) == "2d 3h")
        #expect(left(-1) == "expired")
        #expect(MenuBarText.certificate(.forever, now: now) == nil)
    }

    @Test func unknownNamesInSettingsFallBackToDefaults() throws {
        let json = #"{"menuBar": {"style": "sparkles", "text": "jobs", "colored": false}}"#
        let decoded = try JSONDecoder().decode(Preferences.self, from: Data(json.utf8))
        var expected = MenuBarPreferences()
        expected.text = .jobs
        expected.colored = false
        #expect(decoded.menuBar == expected)
    }
}

/// Run for every site in the catalog, so a new entry is checked without a test of its own.
@Suite struct CatalogTests {
    static let siteIDs = Catalog.builtIn.sites.map(\.id)

    /// Sites whose feed lists only recent incidents and had none when it was saved, so their
    /// fixture rightly yields nothing. `AllianceFormatTests` reads their older entries.
    static let quiet: Set<String> = ["narval", "tamia", "trillium", "vulcan"]

    private func site(_ id: String) throws -> Site {
        try #require(Catalog.builtIn.site(id))
    }

    @Test func idsAreUniqueAndPlain() {
        #expect(Set(Self.siteIDs).count == Self.siteIDs.count)
        #expect(Self.siteIDs.allSatisfy { !$0.isEmpty && $0.allSatisfy { $0.isLowercase || $0.isNumber || $0 == "-" } })
    }

    @Test func firstLaunchShowsThreeClusters() {
        #expect(Cluster.defaults.map(\.name) == ["JUPITER", "Arrhenius", "Leonardo"])
        #expect(Cluster.defaults.allSatisfy { Catalog.builtIn.site($0.site) != nil && $0.statusPage != nil })
    }

    @Test func knownClusterNamesAreUnique() {
        let names = Catalog.builtIn.sites.flatMap(\.clusters).map(\.name)
        #expect(Set(names).count == names.count)
    }

    /// A known cluster whose patterns select nothing would be switched on and stay empty.
    @Test(arguments: siteIDs) func knownClustersMatchTheFixture(id: String) throws {
        let site = try site(id)
        let documents = try clientFixtures(site)
        #expect(!site.clusters.isEmpty)
        let statuses = try site.clusters.map { try site.format.parse(documents, for: site.cluster($0), now: now) }
        #expect(
            Self.quiet.contains(id)
                || statuses.contains { !($0.services.isEmpty && $0.maintenances.isEmpty && $0.news.isEmpty) })
        // The site's own feed alone: a supplement tells the health of the systems it lists only,
        // and only while something is wrong with them.
        let own = try siteFixtures(site) + Array(repeating: Data(), count: site.supplementRequests.count)
        let everything = try site.format.parse(own, for: Cluster(name: "All", site: id, match: []), now: now)
        if !everything.services.isEmpty {
            // The site reports health, so each of its clusters must find its own.
            let alone = try site.clusters.map { try site.format.parse(own, for: site.cluster($0), now: now) }
            for (known, status) in zip(site.clusters, alone) {
                #expect(!status.services.isEmpty, "\(known.name) matches no service at \(site.name)")
            }
        }
    }

    @Test(arguments: siteIDs) func describesItself(id: String) throws {
        let site = try site(id)
        let texts = [
            site.name, site.country, site.format.summary, site.format.matchTarget, site.format.emptyText,
        ]
        #expect(texts.allSatisfy { !$0.isEmpty })
    }

    @Test(arguments: siteIDs) func requestsOnlyHTTPS(id: String) throws {
        let site = try site(id)
        #expect(!site.requests.isEmpty)
        let urls = site.requests + site.fallbackRequests + site.supplementRequests + [site.statusPage]
        #expect(urls.allSatisfy { $0.scheme == "https" && $0.host() != nil })
    }

    @Test(arguments: siteIDs) func readsItsFixture(id: String) throws {
        let site = try site(id)
        let documents = try clientFixtures(site)
        #expect(documents.count == site.requests.count + site.supplementRequests.count)
        // No pattern matches everything, so a real response must yield something.
        let status = try site.format.parse(documents, for: Cluster(name: "All", site: id, match: []), now: now)
        #expect(
            Self.quiet.contains(id)
                || !(status.services.isEmpty && status.maintenances.isEmpty && status.news.isEmpty))
        #expect(status.fetchedAt == now)
    }

    @Test(arguments: siteIDs) func failsCleanlyOnABrokenFeed(id: String) throws {
        let site = try site(id)
        let cluster = Cluster(name: "All", site: id, match: [])
        let garbage = Array(repeating: Data("<html>Service unavailable</html>".utf8), count: site.requests.count)
        #expect(throws: (any Error).self) { try site.format.parse(garbage, for: cluster, now: now) }
        #expect(throws: FeedError.self) { try site.format.parse([Data](), for: cluster, now: now) }
    }
}

@Suite struct HealthKeywordTests {
    @Test(arguments: [
        ("operational", Health.ok), ("UP", .ok), ("Online", .ok), ("active", .ok), ("OPERATIONAL", .ok),
        ("degraded_performance", .degraded), ("Minor", .degraded),
        ("partial_outage", .major), ("major", .major),
        ("major_outage", .down), ("Full outage", .down), ("critical", .down), ("Down", .down), ("offline", .down),
        // Instatus writes its words without spaces.
        ("HASISSUES", .degraded), ("DEGRADEDPERFORMANCE", .degraded), ("MINOROUTAGE", .degraded),
        ("PARTIALOUTAGE", .major), ("MAJOROUTAGE", .down),
    ])
    func mapsCommonWords(word: String, expected: Health) {
        #expect(Health(keyword: word) == expected)
    }

    @Test(arguments: ["under_maintenance", "UNDERMAINTENANCE", "maintenance", "unknown", "", "fine, probably"])
    func neverGuesses(word: String) {
        #expect(Health(keyword: word) == nil)
    }
}

@Suite struct StatuspageFormatTests {
    let format = StatuspageFormat()
    let setonix = Cluster(name: "Setonix", site: "pawsey", match: ["Setonix"])

    @Test func requestsTheSummaryOfThePage() throws {
        let site = try #require(Catalog.builtIn.site("pawsey"))
        #expect(site.requests.map(\.absoluteString) == ["https://status.pawsey.org.au/api/v2/summary.json"])
    }

    @Test func selectsComponentsByNameOrGroup() throws {
        let status = try format.parse(siteFixtures("pawsey"), for: setonix, now: saved)
        let names = status.services.map(\.name)
        // "Login nodes" does not mention Setonix but is listed under it.
        #expect(names.contains("Setonix") && names.contains("Login nodes") && names.contains("Setonix gpu partition"))
        #expect(!names.contains("Banksia"))
        #expect(status.health == .ok)
    }

    @Test func readsScheduledMaintenanceWithItsEnd() throws {
        let status = try format.parse(siteFixtures("pawsey"), for: setonix, now: saved)
        let window = try #require(status.nextMaintenance)
        #expect(window.title == "Pawsey Scheduled Maintenance (December)")
        #expect(window.start == date("2026-12-01T00:00:00Z"))
        #expect(window.end == date("2026-12-01T08:00:00Z"))
        #expect(window.url?.host() == "stspg.io")
        let during = try format.parse(siteFixtures("pawsey"), for: setonix, now: date("2026-12-01T03:00:00Z"))
        #expect(during.isInMaintenance(at: date("2026-12-01T03:00:00Z")))
        let after = try format.parse(siteFixtures("pawsey"), for: setonix, now: date("2026-12-02T00:00:00Z"))
        #expect(after.maintenances.isEmpty)
    }

    @Test func openIncidentsReachOnlyTheClustersTheyAffect() throws {
        let banksia = Cluster(name: "Banksia", site: "pawsey", match: ["Banksia"])
        let affected = try format.parse(siteFixtures("pawsey"), for: banksia, now: saved)
        #expect(affected.news.map(\.title) == ["Banksia - shared filesystem issues affecting service"])
        #expect(try format.parse(siteFixtures("pawsey"), for: setonix, now: saved).news.isEmpty)
    }

    @Test func theSameFormatReadsAnotherSite() throws {
        let site = try #require(Catalog.builtIn.site("nesi"))
        let status = try format.parse(siteFixtures(site), for: site.cluster(site.clusters[0]), now: saved)
        let names = status.services.map(\.name)
        #expect(names.contains("Login to Mahuika") && names.contains("Jobs running on HPC"))
        #expect(!names.contains { $0.contains("FlexiHPC") })
        #expect(status.nextMaintenance?.title == "Scheduled maintenance: Mahuika lander nodes")
        #expect(status.nextMaintenance?.start == date("2026-11-29T19:30:00Z"))
    }

    @Test func readsCHTCByComponentAndGroup() throws {
        let site = try #require(Catalog.builtIn.site("chtc"))
        #expect(site.requests.map(\.absoluteString) == ["https://status.chtc.wisc.edu/api/v2/summary.json"])
        func status(_ name: String) throws -> ClusterStatus {
            let known = try #require(site.clusters.first { $0.name == name })
            return try format.parse(siteFixtures(site), for: site.cluster(known), now: savedLater)
        }
        let htc = try status("CHTC HTC")
        // The pool and the system itself were under maintenance, which is not a health.
        #expect(
            htc.services.map(\.name) == [
                "Access Points", "External Pools (OSPool, Campus HTCondor Pools)", "File Transfers",
                "Staging and Projects Space",
            ])
        // The only window was due to end on 2026-11-19.
        #expect(htc.maintenances.isEmpty)
        let hpc = try status("CHTC HPC")
        let names = hpc.services.map(\.name)
        #expect(names.contains("Cluster Nodes and Jobs") && names.contains("High Performance Computing (HPC) System"))
        #expect(!names.contains("Access Points"))
        #expect(hpc.health == .ok)
        #expect(try status("Tiger").services == [ServiceStatus(name: "Tiger Cluster", health: .ok)])
    }

    @Test func readsUCDavisClustersAndTheirIncidents() throws {
        let site = try #require(Catalog.builtIn.site("ucdavis"))
        #expect(site.requests.map(\.absoluteString) == ["https://status.hpc.ucdavis.edu/api/v2/summary.json"])
        func status(_ name: String) throws -> ClusterStatus {
            let known = try #require(site.clusters.first { $0.name == name })
            return try format.parse(siteFixtures(site), for: site.cluster(known), now: savedLater)
        }
        let farm = try status("Farm")
        #expect(farm.services.map(\.name) == ["Cluster: Farm", "Login Node", "Scheduler (Slurm)"])
        // The storage was degraded, but it is not among Farm's components.
        #expect(farm.health == .ok)
        #expect(
            farm.news.map(\.title) == [
                "Storage Array FS7 Offline. HPC@UCD is unable to process new storage orders.",
                "Quobyte issues accessing some files",
            ])
        #expect(try status("Hive").news.count == 2)
        // Both incidents name Farm and Hive only.
        let franklin = try status("Franklin")
        #expect(franklin.services.map(\.name) == ["Cluster: Franklin", "Login Node", "Scheduler (Slurm)"])
        #expect(franklin.news.isEmpty)
    }

    @Test func maintenanceAndUnknownWordsAreNotHealth() throws {
        let page = #"""
            {"components": [
              {"id": "a", "name": "Alpha login", "status": "under_maintenance"},
              {"id": "b", "name": "Alpha queue", "status": "something_new"},
              {"id": "c", "name": "Alpha storage", "status": "partial_outage"}]}
            """#
        let cluster = Cluster(name: "Alpha", site: "pawsey", match: ["Alpha"])
        let status = try format.parse(Data(page.utf8), for: cluster, now: saved)
        #expect(status.services == [ServiceStatus(name: "Alpha storage", health: .major)])
    }
}

@Suite struct InstatusFormatTests {
    let format = InstatusFormat()
    let cannon = Cluster(name: "Cannon", site: "fasrc", match: ["FAS Research Computing"])
    let alpha = Cluster(name: "Alpha", site: "fasrc", match: ["Alpha"])

    private func parse(_ json: String, for cluster: Cluster) throws -> ClusterStatus {
        try format.parse(Data(json.utf8), for: cluster, now: savedLater)
    }

    @Test func readsThePageHealthAndItsMaintenance() throws {
        let status = try format.parse(siteFixtures("fasrc"), for: cannon, now: savedLater)
        #expect(status.services == [ServiceStatus(name: "FAS Research Computing", health: .ok)])
        #expect(status.news.isEmpty)
        #expect(status.maintenances.count == 1)
        let window = try #require(status.nextMaintenance)
        #expect(window.title == "FASRC Monthly Maintenance December 7, 2026 9am - 1pm")
        #expect(window.start == date("2026-12-07T14:00:00Z"))
        // 240 minutes later.
        #expect(window.end == date("2026-12-07T18:00:00Z"))
        #expect(window.url?.host() == "status.rc.fas.harvard.edu")
    }

    @Test func aClusterThatDoesNotMatchThePageSeesOnlyItsOwnTitles() throws {
        let other = try format.parse(siteFixtures("fasrc"), for: alpha, now: savedLater)
        #expect(other == ClusterStatus(fetchedAt: savedLater))
        let monthly = Cluster(name: "Monthly", site: "fasrc", match: ["Monthly Maintenance"])
        let status = try format.parse(siteFixtures("fasrc"), for: monthly, now: savedLater)
        #expect(status.maintenances.count == 1)
        // The page's health is not this cluster's.
        #expect(status.health == nil)
    }

    @Test func keepsMaintenanceInProgressAndDropsFinished() throws {
        let during = try format.parse(siteFixtures("fasrc"), for: cannon, now: date("2026-12-07T15:00:00Z"))
        #expect(during.isInMaintenance(at: date("2026-12-07T15:00:00Z")))
        let after = try format.parse(siteFixtures("fasrc"), for: cannon, now: date("2026-12-07T18:30:00Z"))
        #expect(after.maintenances.isEmpty)
    }

    // The fixture has no incident; these follow the Instatus documentation.
    @Test func anOpenIncidentMakesThePageHealthWorse() throws {
        let page = #"""
            {"page": {"name": "FAS Research Computing", "url": "https://example.org", "status": "HASISSUES"},
             "activeIncidents": [
               {"id": "a", "name": "Alpha login fails", "started": "2026-11-30T05:00:00.000Z",
                "status": "INVESTIGATING", "impact": "MAJOROUTAGE", "url": "https://example.org/a",
                "updatedAt": "2026-11-30T06:00:00.000Z"},
               {"id": "b", "name": "Beta is slow", "started": "2026-11-29T05:00:00.000Z",
                "status": "RESOLVED", "impact": "MAJOROUTAGE", "updatedAt": "2026-11-29T06:00:00.000Z"}]}
            """#
        let status = try parse(page, for: cannon)
        #expect(status.services == [ServiceStatus(name: "FAS Research Computing", health: .down)])
        #expect(status.news == [NewsItem(title: "Alpha login fails", body: "", date: date("2026-11-30T06:00:00Z"))])
        // Another cluster gets the incident that names it, but not the page's health.
        #expect(try parse(page, for: alpha).news.count == 1)
        #expect(try parse(page, for: alpha).health == nil)
        let plain = #"{"page": {"name": "FAS Research Computing", "status": "HASISSUES"}}"#
        #expect(try parse(plain, for: cannon).health == .degraded)
    }

    @Test(arguments: ["UNDERMAINTENANCE", "SOMETHINGNEW", ""])
    func maintenanceAndUnknownWordsAreNotHealth(word: String) throws {
        // Not even when an incident claims to have no impact.
        let page = #"""
            {"page": {"name": "FAS Research Computing", "status": "\#(word)"},
             "activeIncidents": [
               {"name": "Notice", "impact": "OPERATIONAL", "updatedAt": "2026-11-30T06:00:00.000Z"}],
             "activeMaintenances": [
               {"name": "Running", "start": "2026-11-30T07:00:00.000Z", "status": "INPROGRESS", "duration": "60"},
               {"name": "Over", "start": "2026-11-30T06:00:00.000Z", "status": "COMPLETED", "duration": 600},
               {"name": "Open", "start": "2026-12-01T06:00:00.000Z", "status": "NOTSTARTEDYET", "duration": null}]}
            """#
        let status = try parse(page, for: cannon)
        #expect(status.services.isEmpty)
        #expect(status.health == nil)
        // The duration is read as a number or as text; without one the window has no end.
        #expect(
            status.maintenances == [
                Maintenance(title: "Running", start: date("2026-11-30T07:00:00Z"), end: date("2026-11-30T08:00:00Z")),
                Maintenance(title: "Open", start: date("2026-12-01T06:00:00Z")),
            ])
        #expect(status.isInMaintenance(at: savedLater))
    }

    @Test func incidentsOfAnUnexpectedShapeAreSkipped() throws {
        let page = #"{"page": {"name": "FAS Research Computing", "status": "UP"}, "activeIncidents": {"count": 2}}"#
        let status = try parse(page, for: cannon)
        #expect(status.health == .ok)
        #expect(status.news.isEmpty)
    }
}

@Suite struct ACCESSFormatTests {
    let format = ACCESSFormat()

    private func cluster(_ name: String) throws -> Cluster {
        let site = try #require(Catalog.builtIn.site("access"))
        return site.cluster(try #require(site.clusters.first { $0.name == name }))
    }

    @Test func readsOnlyTheOutagesOfThisClustersResources() throws {
        let anvil = try format.parse(siteFixtures("access"), for: cluster("Anvil"), now: savedLater)
        #expect(
            anvil.maintenances == [
                Maintenance(
                    title: "Anvil Downtime (December 4-6)", start: date("2026-11-24T16:00:00Z"),
                    end: date("2026-12-05T05:59:00Z"))
            ])
        let bridges = try format.parse(siteFixtures("access"), for: cluster("Bridges-2"), now: savedLater)
        #expect(
            bridges.maintenances.map(\.title) == [
                "Bridges-2 Migration Scheduled Downtime: November 9 Through December 2026"
            ])
        #expect(bridges.nextMaintenance?.start == date("2026-11-09T14:00:00Z"))
        #expect(bridges.nextMaintenance?.end == date("2026-12-14T17:00:00Z"))
        #expect(bridges.isInMaintenance(at: savedLater))
        #expect(bridges.news.isEmpty)
    }

    @Test func anOutageWithoutAnEndIsShownWithItsText() throws {
        let anvil = try format.parse(siteFixtures("access"), for: cluster("Anvil"), now: savedLater)
        #expect(anvil.news.count == 1)
        let item = try #require(anvil.news.first)
        #expect(item.title == "Anvil Login Issues")
        #expect(item.date == date("2026-11-19T06:02:00Z"))
        #expect(item.body.hasPrefix("Update:\nAs of 11/19/26 @ 3 PM EDT, Anvil login issues have been resolved."))
        #expect(item.body.hasSuffix("\nThe Anvil Team"))
        #expect(!item.body.contains("<") && !item.body.contains("&nbsp;"))
    }

    @Test func theFeedHasNoHealth() throws {
        // No outage was listed for Delta. That is not a report that Delta works.
        let delta = try format.parse(siteFixtures("access"), for: cluster("Delta"), now: savedLater)
        #expect(delta == ClusterStatus(fetchedAt: savedLater))
        #expect(delta.health == nil)
        #expect(try format.parse(siteFixtures("access"), for: cluster("Anvil"), now: savedLater).health == nil)
    }

    @Test func dropsAnOutageThatIsOver() throws {
        let later = date("2026-12-06T00:00:00Z")
        #expect(try format.parse(siteFixtures("access"), for: cluster("Anvil"), now: later).maintenances.isEmpty)
        #expect(try format.parse(siteFixtures("access"), for: cluster("Bridges-2"), now: later).maintenances.count == 1)
    }

    // The fixture names only Anvil, Bridges-2 and Neocortex. The other resource IDs here were
    // read from the full list of ACCESS news on 2026-11-30, which is not kept; "deltaai" is
    // made up, to show that Delta's patterns leave a machine with a longer name alone.
    @Test(arguments: [
        ("Delta", ["Delta CPU"]), ("Expanse", ["Expanse"]), ("Jetstream2", ["Jetstream2"]), ("Ookami", ["Ookami"]),
        ("Anvil", []),
    ])
    func knownClustersSelectTheirResources(name: String, expected: [String]) throws {
        let feed = #"""
            {"results": [
              {"Subject": "Delta CPU", "OutageStart": "2026-12-01T14:00:00Z", "OutageEnd": "2026-12-01T20:00:00Z",
               "OutageType": "Full", "AffectedResources": [
                 {"ResourceID": "delta-cpu.ncsa.access-ci.org"}, {"ResourceID": "delta.ncsa.access-ci.org"}]},
              {"Subject": "Another machine", "OutageStart": "2026-12-01T14:00:00Z",
               "OutageEnd": "2026-12-01T20:00:00Z", "OutageType": "Full",
               "AffectedResources": [{"ResourceID": "deltaai.ncsa.access-ci.org"}]},
              {"Subject": "Expanse", "OutageStart": "2026-12-02T14:00:00Z", "OutageEnd": "2026-12-02T20:00:00Z",
               "OutageType": "Partial", "AffectedResources": [
                 {"ResourceID": "expanse-gpu.sdsc.access-ci.org"}, {"ResourceID": "expanse.sdsc.access-ci.org"}]},
              {"Subject": "Jetstream2", "OutageStart": "2026-12-03T14:00:00Z", "OutageEnd": "2026-12-03T20:00:00Z",
               "OutageType": "Degraded", "AffectedResources": [{"ResourceID": "jetstream2-gpu.indiana.access-ci.org"}]},
              {"Subject": "Ookami", "OutageStart": "2026-12-04T14:00:00Z", "OutageEnd": "2026-12-04T20:00:00Z",
               "OutageType": "Full", "AffectedResources": [{"ResourceID": "ookami.sbu.access-ci.org"}]},
              {"Subject": "Everyone", "OutageStart": "2026-12-05T14:00:00Z", "OutageEnd": "2026-12-05T20:00:00Z",
               "OutageType": "Full", "AffectedResources": []}]}
            """#
        let status = try format.parse(Data(feed.utf8), for: cluster(name), now: savedLater)
        #expect(status.maintenances.map(\.title) == expected)
        // An outage that names no resource reaches only a cluster without patterns.
        let all = Cluster(name: "All", site: "access", match: [])
        #expect(try format.parse(Data(feed.utf8), for: all, now: savedLater).maintenances.count == 6)
    }

    @Test func noticesAreNewsAndAnOpenEndedFutureOutageIsAWindow() throws {
        let feed = #"""
            {"results": [
              {"Subject": " New scheduler ", "Content": "<p>Slurm &amp; friends</p>",
               "OutageStart": "2026-12-01T14:00:00Z", "OutageEnd": "2026-12-20T20:00:00Z",
               "OutageType": "Reconfiguration", "AffectedResources": [{"ResourceID": "anvil.purdue.access-ci.org"}]},
              {"Subject": "Power work", "OutageStart": "2026-12-02T14:00:00Z", "OutageEnd": null,
               "OutageType": "A new type", "AffectedResources": [{"ResourceID": "anvil.purdue.access-ci.org"}]}]}
            """#
        let status = try format.parse(Data(feed.utf8), for: cluster("Anvil"), now: savedLater)
        #expect(
            status.news == [
                NewsItem(title: "New scheduler", body: "Slurm & friends", date: date("2026-12-01T14:00:00Z"))
            ])
        #expect(status.maintenances == [Maintenance(title: "Power work", start: date("2026-12-02T14:00:00Z"))])
        #expect(status.health == nil)
    }

    @Test func stripsHTML() {
        let html =
            "<p dir=\"ltr\"><span>Dear&nbsp;users,</span></p>\n\n<ul><li>one</li><li>a &lt; b</li></ul>"
            + "<p>See <a href=\"https://example.org\">the   page</a>.<br/>Thanks</p>"
        #expect(plainText(html: html) == "Dear users,\none\na < b\nSee the page.\nThanks")
        #expect(plainText(html: "") == "")
    }
}

@Suite struct StatuspalFormatTests {
    let format = StatuspalFormat()

    @Test func readsHealthFromTheServiceTree() throws {
        let betzy = Cluster(name: "Betzy", site: "sigma2", match: ["Betzy"])
        let status = try format.parse(siteFixtures("sigma2"), for: betzy, now: saved)
        #expect(status.services == [ServiceStatus(name: "Betzy", health: .degraded)])
        #expect(status.news.map(\.title) == ["Interactive jobs fails on login-1 on Betzy"])
        #expect(status.news.first?.date == date("2026-10-02T08:59:04Z"))
    }

    @Test func noticesReachOnlyTheirServices() throws {
        let saga = Cluster(name: "Saga", site: "sigma2", match: ["Saga"])
        let status = try format.parse(siteFixtures("sigma2"), for: saga, now: saved)
        #expect(status.services == [ServiceStatus(name: "Saga", health: .ok)])
        #expect(status.news.map(\.title) == ["Saga: possible warnings about exceeded quota"])
    }

    @Test func aParentBringsItsChildren() throws {
        let hpc = Cluster(name: "HPC", site: "sigma2", match: ["High Performance Computing"])
        let status = try format.parse(siteFixtures("sigma2"), for: hpc, now: saved)
        #expect(status.services.map(\.name) == ["High Performance Computing", "Betzy", "Saga", "Olivia"])
    }

    @Test func runningMaintenanceIsAWindowNotAHealthLevel() throws {
        let emmy = Cluster(name: "Emmy", site: "gwdg", match: ["Emmy"])
        let status = try format.parse(siteFixtures("gwdg"), for: emmy, now: saved)
        // Emmy P4 is marked "scheduled", so only P3 reports health.
        #expect(status.services == [ServiceStatus(name: "Emmy P3 (CPU-Only)", health: .ok)])
        let window = try #require(status.maintenances.first)
        // The page is in German; the English title is preferred.
        #expect(window.title == "Emmy Phase 4 Under Construction")
        #expect(window.start == date("2026-11-18T14:08:16Z"))
        #expect(window.end == nil)
    }
}

@Suite struct LUMIFormatTests {
    let format = LUMIFormat()
    let site = Catalog.builtIn.site("lumi")

    @Test func requestsThreeEndpoints() throws {
        let paths = try #require(site).requests.map(\.path)
        #expect(paths == ["/api/status", "/api/maintenance", "/api/incidents"])
    }

    @Test func theKnownClusterWatchesComputeAndLogin() throws {
        let site = try #require(site)
        let status = try format.parse(siteFixtures(site), for: site.cluster(site.clusters[0]), now: saved)
        #expect(status.services.map(\.name) == ["Login Nodes", "LUMI-C", "LUMI-G"])
        #expect(status.health == .ok)
        // The incident on LUMI-D does not concern it.
        #expect(status.news.isEmpty)
    }

    @Test func anIncidentFollowsItsComponent() throws {
        let lumiD = Cluster(name: "LUMI-D", site: "lumi", match: ["LUMI-D"])
        let status = try format.parse(siteFixtures("lumi"), for: lumiD, now: saved)
        #expect(status.health == .down)
        #expect(status.news.map(\.title) == ["LUMI-D nodes closed due to security reasons"])
    }

    @Test func maintenanceIsReadWhenItLooksLikeAnIncidentAndSkippedWhenItDoesNot() throws {
        var documents = try siteFixtures("lumi")
        let all = Cluster(name: "LUMI", site: "lumi", match: [])
        documents[1] = Data(
            #"{"maintenance": [{"title": "Cooling work", "start_time": "2026-12-10T06:00:00+00:00", "end_time": "2026-12-10T18:00:00+00:00"}]}"#
                .utf8)
        let status = try format.parse(documents, for: all, now: saved)
        #expect(status.nextMaintenance?.title == "Cooling work")
        #expect(status.nextMaintenance?.end == date("2026-12-10T18:00:00Z"))

        documents[1] = Data(#"{"maintenance": [{"unexpected": true}, 3]}"#.utf8)
        let unknownShape = try format.parse(documents, for: all, now: saved)
        #expect(unknownShape.maintenances.isEmpty)
        #expect(!unknownShape.services.isEmpty)
    }
}

@Suite struct NERSCFormatTests {
    let format = NERSCFormat()
    let perlmutter = Cluster(name: "Perlmutter", site: "nersc", match: ["Perlmutter"])

    @Test func readsHealthAndPlannedOutagesInPacificTime() throws {
        let status = try format.parse(siteFixtures("nersc"), for: perlmutter, now: saved)
        #expect(status.services == [ServiceStatus(name: "Perlmutter", health: .ok)])
        #expect(status.maintenances.map(\.title) == ["Perlmutter Monthly Maintenance"])
        // 06:00 to 22:00 in Berkeley, in winter.
        #expect(status.nextMaintenance?.start == date("2026-12-16T14:00:00Z"))
        #expect(status.nextMaintenance?.end == date("2026-12-17T06:00:00Z"))
    }

    @Test func anOutageListedUnderSeveralSystemsAppearsOnce() throws {
        let all = Cluster(name: "NERSC", site: "nersc", match: [])
        let status = try format.parse(siteFixtures("nersc"), for: all, now: saved)
        #expect(
            status.maintenances.map(\.title) == [
                "HPSS Archive - Planned Maintenance", "Perlmutter Monthly Maintenance",
            ])
    }

    @Test func localTimesFollowDaylightSaving() {
        let zone = NERSCFormat.timeZone
        #expect(parseLocalDate("2026-12-16T06:00:00", in: zone) == date("2026-12-16T14:00:00Z"))
        #expect(parseLocalDate("2026-07-01T06:00:00", in: zone) == date("2026-07-01T13:00:00Z"))
    }
}

@Suite struct OLCFFormatTests {
    @Test func readsResourceHealth() throws {
        let frontier = Cluster(name: "Frontier", site: "olcf", match: ["Frontier"])
        let status = try OLCFFormat().parse(siteFixtures("olcf"), for: frontier, now: saved)
        #expect(status.services == [ServiceStatus(name: "Frontier", health: .ok)])
    }
}

@Suite struct TACCFormatTests {
    let format = TACCFormat()

    @Test func readsSystemHealth() throws {
        let stampede = Cluster(name: "Stampede3", site: "tacc", match: ["Stampede3"])
        let status = try format.parse(siteFixtures("tacc"), for: stampede, now: saved)
        #expect(status.services == [ServiceStatus(name: "Stampede3", health: .ok)])
        #expect(status.maintenances.isEmpty)
    }

    @Test func mapsTheFlagsToTheStandardLevels() throws {
        let feed = #"""
            {"Alpha": {"online": false, "reachable": true},
             "Beta": {"online": true, "reachable": true, "queues_down": true},
             "Gamma": {"online": true, "reachable": true, "in_maintenance": true},
             "Delta": {"online": true, "reachable": true, "next_maintenance": "2026-12-08T08:00:00-06:00"},
             "Epsilon": {"online": true, "reachable": true, "next_maintenance": {"not": "a date"}}}
            """#
        let all = Cluster(name: "All", site: "tacc", match: [])
        let status = try format.parse(Data(feed.utf8), for: all, now: saved)
        #expect(
            status.services == [
                ServiceStatus(name: "Alpha", health: .down), ServiceStatus(name: "Beta", health: .major),
                ServiceStatus(name: "Delta", health: .ok), ServiceStatus(name: "Epsilon", health: .ok),
            ])
        // In maintenance is a window, dated to the start of the day so it stays the same all day.
        #expect(
            status.maintenances == [
                Maintenance(title: "Gamma maintenance in progress", start: date("2026-11-28T00:00:00Z")),
                Maintenance(title: "Delta maintenance", start: date("2026-12-08T14:00:00Z")),
            ])
    }
}

@Suite struct StatusReportTests {
    private let jupiter = Cluster(name: "JUPITER", site: "jsc", match: ["JUPITER"])
    private let leonardo = Cluster(name: "Leonardo", site: "cineca", match: ["Leonardo"])

    private func cache() throws -> Cache {
        var cache = Cache()
        cache.statuses["JUPITER"] = try JSCFormat().parse(fixture("jsc"), for: jupiter, now: now)
        cache.statuses["Leonardo"] = try CinecaFormat().parse(fixture("cineca"), for: leonardo, now: now)
        cache.jobs["JUPITER"] = JobSnapshot(jobs: [], fetchedAt: now)
        return cache
    }

    @Test func describesEachShownCluster() throws {
        var hidden = Cluster(name: "JUWELS", site: "jsc", match: ["JUWELS"])
        hidden.isEnabled = false
        let lab = Cluster(name: "Lab", site: nil, match: [], sshHost: "lab")
        let report = StatusReport(
            clusters: [jupiter, hidden, leonardo, lab], cache: try cache(), preferences: Preferences(), now: now)
        #expect(report.version == 1)
        #expect(report.clusters.map(\.name) == ["JUPITER", "Leonardo", "Lab"])

        let first = try #require(report.entry(named: "jupiter"))
        #expect(first.health == "major")
        #expect(first.nextMaintenance?.start == date("2026-12-07T08:00:00Z"))
        #expect(first.jobs == StatusReport.JobCounts(running: 0, pending: 0, checkedAt: now))
        #expect(first.updatedAt == now && !first.stale)

        // CINECA publishes maintenance and no health.
        let second = try #require(report.entry(named: "Leonardo"))
        #expect(second.health == nil)
        #expect(second.nextMaintenance?.end == date("2026-12-15T16:00:00Z"))

        // No status page means nothing that could be out of date.
        let third = try #require(report.entry(named: "Lab"))
        #expect(third.site == nil && third.updatedAt == nil && !third.stale)
    }

    @Test func statusGoesStaleAfterTwoIntervalsOrWhenPausedOrNeverRead() throws {
        let preferences = Preferences()
        let limit = 2 * preferences.refreshPolicy.interval
        func stale(_ preferences: Preferences, at time: Date) throws -> Bool? {
            StatusReport(clusters: [jupiter], cache: try cache(), preferences: preferences, now: time).clusters.first?
                .stale
        }
        #expect(try stale(preferences, at: now.addingTimeInterval(limit)) == false)
        #expect(try stale(preferences, at: now.addingTimeInterval(limit + 1)) == true)

        var paused = preferences
        paused.pausedUntil = .distantFuture
        #expect(try stale(paused, at: now) == true)

        let neverRead = StatusReport(clusters: [jupiter], cache: Cache(), preferences: preferences, now: now)
        #expect(neverRead.clusters.first?.stale == true)
    }

    @Test func maintenanceInProgressNeedsAKnownEnd() throws {
        let during = date("2026-12-15T10:00:00Z")
        var cache = Cache()
        cache.statuses["Leonardo"] = try CinecaFormat().parse(fixture("cineca"), for: leonardo, now: during)
        let report = StatusReport(clusters: [leonardo], cache: cache, preferences: Preferences(), now: during)
        #expect(report.clusters.first?.maintenanceInProgress == true)
    }

    @Test func aMaintenanceCarriesItsDetails() throws {
        var cache = Cache()
        let window = Maintenance(title: "Work", start: now, details: "Login nodes: Partial outage")
        cache.statuses["Leonardo"] = ClusterStatus(maintenances: [window], fetchedAt: now)
        let report = StatusReport(clusters: [leonardo], cache: cache, preferences: Preferences(), now: now)
        #expect(report.clusters.first?.nextMaintenance?.details == "Login nodes: Partial outage")
    }
}

@Suite struct ClusterCheckTests {
    private func entry(
        health: String? = "ok", inMaintenance: Bool = false, nextStart: Date? = nil, stale: Bool = false
    ) -> StatusReport.Entry {
        StatusReport.Entry(
            name: "JUPITER", site: "jsc", health: health, maintenanceInProgress: inMaintenance,
            nextMaintenance: nextStart.map { StatusReport.Window(title: "Monthly maintenance", start: $0) },
            announcements: [], jobs: nil, updatedAt: now, stale: stale)
    }

    @Test func aHealthyClusterIsReady() {
        #expect(ClusterCheck(entry(), maintenanceWithin: 86400, now: now) == .ready)
        // A site that reports no health cannot be told apart from a healthy one.
        #expect(ClusterCheck(entry(health: nil), maintenanceWithin: 0, now: now).exitCode == 0)
    }

    @Test(arguments: [("degraded", Int32(1)), ("major", 1), ("down", 1)])
    func anUnhealthyClusterExitsWithOne(health: String, code: Int32) {
        #expect(ClusterCheck(entry(health: health), maintenanceWithin: 0, now: now).exitCode == code)
    }

    @Test func maintenanceCountsOnlyInsideTheWindow() {
        let inTenHours = now.addingTimeInterval(10 * 3600)
        #expect(ClusterCheck(entry(nextStart: inTenHours), maintenanceWithin: 24 * 3600, now: now).exitCode == 2)
        #expect(ClusterCheck(entry(nextStart: inTenHours), maintenanceWithin: 6 * 3600, now: now).exitCode == 0)
        #expect(ClusterCheck(entry(nextStart: inTenHours), maintenanceWithin: 0, now: now).exitCode == 0)
        #expect(ClusterCheck(entry(inMaintenance: true), maintenanceWithin: 0, now: now).exitCode == 2)
    }

    @Test func staleStatusWinsOverEverythingElse() {
        let answer = ClusterCheck(
            entry(health: "down", inMaintenance: true, stale: true), maintenanceWithin: 0, now: now)
        #expect(answer.exitCode == 3)
        // Health is about now and is reported before maintenance, which may be about later.
        #expect(ClusterCheck(entry(health: "down", inMaintenance: true), maintenanceWithin: 0, now: now).exitCode == 1)
    }
}

@Suite struct CommandLineToolTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "hpcbar-cli-\(UUID().uuidString)")
    private let jupiter = Cluster(name: "JUPITER", site: "jsc", match: ["JUPITER"])
    private let juwels = Cluster(name: "JUWELS", site: "jsc", match: ["JUWELS Booster"])

    /// A data folder as the app would leave it: JUPITER has a major incident, JUWELS Booster is fine.
    private func storage() throws -> Storage {
        let storage = Storage(directory: directory)
        try storage.saveClusters([jupiter, juwels])
        var cache = Cache()
        for cluster in [jupiter, juwels] {
            cache.statuses[cluster.name] = try JSCFormat().parse(fixture("jsc"), for: cluster, now: now)
        }
        try storage.saveCache(cache)
        return storage
    }

    private func decode(_ text: String) throws -> StatusReport {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(StatusReport.self, from: Data(text.utf8))
    }

    @Test func statusAsJSONRoundTrips() throws {
        let result = CommandLineTool.run(["status", "--json"], storage: try storage(), now: now)
        #expect(result.exitCode == 0 && result.error.isEmpty)
        let report = try decode(result.output)
        #expect(report.clusters.map(\.name) == ["JUPITER", "JUWELS"])
        #expect(report.clusters.map(\.health) == ["major", "ok"])
        // Field names are a promise to scripts.
        for key in ["\"version\" : 1", "\"health\"", "\"maintenanceInProgress\"", "\"nextMaintenance\"", "\"stale\""] {
            #expect(result.output.contains(key))
        }
    }

    @Test func statusOfOneClusterIgnoresCase() throws {
        let result = CommandLineTool.run(["status", "juwels", "--json"], storage: try storage(), now: now)
        #expect(try decode(result.output).clusters.map(\.name) == ["JUWELS"])
    }

    @Test func statusAsTextIsATable() throws {
        let lines = CommandLineTool.run(["status"], storage: try storage(), now: now).output.split(separator: "\n")
        #expect(lines.first?.hasPrefix("CLUSTER") == true)
        #expect(lines.count == 3)
        #expect(lines[1].contains("JUPITER") && lines[1].contains("major") && lines[1].contains("2026-12-07T08:00:00Z"))
    }

    @Test func checkAnswersWithItsExitCode() throws {
        let storage = try storage()
        #expect(CommandLineTool.run(["check", "JUWELS"], storage: storage, now: now).exitCode == 0)
        #expect(CommandLineTool.run(["check", "JUPITER"], storage: storage, now: now).exitCode == 1)
        #expect(CommandLineTool.run(["check", "Nowhere"], storage: storage, now: now).exitCode == 3)
        // Two hours later the saved status is too old to act on.
        let later = now.addingTimeInterval(7200)
        let stale = CommandLineTool.run(["check", "JUWELS"], storage: storage, now: later)
        #expect(stale.exitCode == 3 && stale.output.contains("out of date"))
    }

    @Test func checkLooksAheadForMaintenance() throws {
        let leonardo = Cluster(name: "Leonardo", site: "cineca", match: ["Leonardo"])
        let storage = Storage(directory: directory)
        try storage.saveClusters([leonardo])
        // Two days before the maintenance of 15 December, 07:00 UTC.
        let before = date("2026-12-13T07:00:00Z")
        var cache = Cache()
        cache.statuses["Leonardo"] = try CinecaFormat().parse(fixture("cineca"), for: leonardo, now: before)
        try storage.saveCache(cache)
        func code(_ arguments: String...) -> Int32 {
            CommandLineTool.run(["check", "Leonardo"] + arguments, storage: storage, now: before).exitCode
        }
        #expect(code() == 0)
        #expect(code("--no-maintenance-within", "24h") == 0)
        #expect(code("--no-maintenance-within", "3d") == 2)
        #expect(code("--no-maintenance-within", "soon") == 64)
    }

    @Test func neverWritesToTheDataFolder() {
        let empty = Storage(directory: directory.appending(path: "missing"))
        let result = CommandLineTool.run(["status"], storage: empty, now: now)
        #expect(result.exitCode == 3 && result.error.contains("no saved clusters"))
        #expect(!FileManager.default.fileExists(atPath: empty.directory.path))
    }

    @Test func explainsItselfAndRejectsUnknownCommands() {
        #expect(CommandLineTool.run([]).output.contains("Usage:"))
        #expect(CommandLineTool.run(["help"]).output == CommandLineTool.usage)
        #expect(CommandLineTool.run(["refresh"]).exitCode == 64)
    }

    @Test(arguments: [("90m", 5400.0), ("24h", 86400), ("2d", 172800), ("6", 21600)])
    func readsDurations(text: String, seconds: Double) {
        #expect(CommandLineTool.duration(text) == seconds)
    }

    @Test(arguments: ["", "h", "soon", "-2h"])
    func rejectsWhatIsNotADuration(text: String) {
        #expect(CommandLineTool.duration(text) == nil)
    }
}

@Suite struct AllianceFormatTests {
    let format = AllianceFormat()

    private func cluster(_ name: String, match: [String] = []) -> Cluster {
        Cluster(name: name, site: name.lowercased(), match: match)
    }

    private func feed(_ entries: String) -> Data {
        Data("<?xml version=\"1.0\"?><feed xmlns=\"http://www.w3.org/2005/Atom\">\(entries)</feed>".utf8)
    }

    @Test func everySystemIsASiteOfOneGroup() throws {
        let sites = Catalog.builtIn.sites.filter { $0.group == "Alliance Canada" }
        #expect(sites.count == 8)
        #expect(sites.allSatisfy { $0.requests.count == 1 && $0.clusters.count == 1 && $0.clusters[0].match.isEmpty })
        let fir = try #require(Catalog.builtIn.site("fir"))
        #expect(fir.requests.map(\.absoluteString) == ["https://status.alliancecan.ca/system/Fir/all.rss"])
        let group = try #require(Catalog.builtIn.groups.first { $0.name == "Alliance Canada" })
        #expect(group.sites.map(\.id) == sites.map(\.id))
        #expect(group.country == "Canada")
        // A site without a group is listed alone, under its own name.
        #expect(Catalog.builtIn.groups.first { $0.name == "CSCS" }?.sites.map(\.id) == ["cscs"])
    }

    @Test func readsRecentIncidentsNewestFirst() throws {
        let status = try format.parse(siteFixtures("fir"), for: cluster("Fir"), now: savedXML)
        #expect(status.news.count == 2)
        #expect(status.news[0].title == "Problem with login nodes - Problème avec les noeuds de connexion")
        #expect(status.news[0].date == date("2026-11-24T12:30:00Z"))
        #expect(status.news.map(\.date) == status.news.map(\.date).sorted(by: >))
        #expect(status.maintenances.isEmpty)
        #expect(status.services.isEmpty)
        #expect(status.health == nil)
    }

    @Test func dropsIncidentsOlderThanTwoWeeks() throws {
        // tamIA's last incident was on 2026-10-06.
        #expect(try format.parse(siteFixtures("tamia"), for: cluster("tamIA"), now: savedXML).news.isEmpty)
        var patient = AllianceFormat()
        patient.maxAge = 400 * 86400
        patient.maxItems = 100
        let all = try patient.parse(siteFixtures("tamia"), for: cluster("tamIA"), now: savedXML).news
        #expect(all.count == 15)
        #expect(all.last?.title == "Outage - Panne")
        #expect(all.last?.date == date("2025-12-02T21:00:00Z"))
        // The text is the HTML of the entry without its tags.
        #expect(all.last?.body.hasPrefix("A switch has unexpectedly restarted, affecting some servers.") == true)
        #expect(all.allSatisfy { !$0.body.contains("<") })
    }

    @Test func keepsOnlyTitlesMatchingThePatterns() throws {
        let planned = try format.parse(
            siteFixtures("fir"), for: cluster("Fir", match: ["planned outage"]), now: savedXML)
        #expect(planned.news.map(\.title) == ["Planned Outage - Arrêt planifié"])
        let none = try format.parse(siteFixtures("fir"), for: cluster("Fir", match: ["no such thing"]), now: savedXML)
        #expect(none == ClusterStatus(fetchedAt: savedXML))
    }

    /// The fixtures hold nothing in the future, so this shape is assumed.
    @Test func readsAnEntryDatedAheadAsPlannedWork() throws {
        let document = feed(
            """
            <entry><id>1</id><title>Planned Outage</title><content type="html">&lt;p&gt;Soon&lt;/p&gt;</content>
            <link href="https://status.alliancecan.ca/view_incident?incident=1"/>
            <updated>2026-12-03 18:00</updated><published>2026-12-02 13:00</published></entry>
            <entry><id>2</id><title>Open end</title><updated>None</updated><published>2026-12-05 08:00</published></entry>
            <entry><id>3</id><title>No date</title><published>soon</published></entry>
            """)
        let status = try format.parse(document, for: cluster("Fir"), now: savedXML)
        #expect(
            status.maintenances == [
                Maintenance(
                    title: "Planned Outage", start: date("2026-12-02T13:00:00Z"), end: date("2026-12-03T18:00:00Z"),
                    url: URL(string: "https://status.alliancecan.ca/view_incident?incident=1")),
                Maintenance(title: "Open end", start: date("2026-12-05T08:00:00Z")),
            ])
        #expect(status.news.isEmpty)
    }

    @Test func rejectsADocumentThatIsNotAFeed() {
        let rss = Data("<rss><channel><item><title>x</title></item></channel></rss>".utf8)
        #expect(throws: FeedError.self) { try format.parse(rss, for: cluster("Fir"), now: savedXML) }
        #expect(throws: FeedError.self) {
            try format.parse(Data("<feed><entry>".utf8), for: cluster("Fir"), now: savedXML)
        }
    }
}

@Suite struct OneUptimeFormatTests {
    let format = OneUptimeFormat()

    private func cluster(_ name: String) throws -> Cluster {
        let site = try #require(Catalog.builtIn.site("cscs"))
        return try site.cluster(#require(site.clusters.first { $0.name == name }))
    }

    @Test func readsIncidentsAndAnnouncementsNewestFirst() throws {
        let daint = try format.parse(siteFixtures("cscs"), for: cluster("Daint"), now: savedXML)
        #expect(
            daint.news.map(\.title) == [
                "Announcement: Upcoming per-user quotas on iopsstor /scratch", "Incident: Issue with capstor",
                "Incident: Issue with Capstor",
            ])
        #expect(daint.news[1].date == date("2026-11-25T06:57:59Z"))
        #expect(daint.news[1].body.hasPrefix("We are investigating a problem affecting the capstor/store file system"))
        #expect(daint.maintenances.isEmpty)
        #expect(daint.services.isEmpty)
        #expect(daint.health == nil)
    }

    @Test func keepsOnlyTitlesMatchingTheCluster() throws {
        // Eiger does not use Iopsstor, so the announcement about it is left out.
        let eiger = try format.parse(siteFixtures("cscs"), for: cluster("Eiger"), now: savedXML)
        #expect(
            eiger.news.map(\.date)
                == ["2026-11-25T06:57:59Z", "2026-11-23T14:45:00Z"].map(date))
        let other = Cluster(name: "Other", site: "cscs", match: ["no such thing"])
        #expect(try format.parse(siteFixtures("cscs"), for: other, now: savedXML) == ClusterStatus(fetchedAt: savedXML))
    }

    @Test func bristenHasItsOwnTitlesAndThoseOfIopsstor() throws {
        // Its GPU nodes were away from 29 September to 4 December, so this was running when the
        // feed was saved. Capstor is not among its patterns, so those incidents are left out.
        let bristen = try format.parse(siteFixtures("cscs"), for: cluster("Bristen"), now: savedXML)
        #expect(
            bristen.maintenances == [
                Maintenance(
                    title: "Bristen GPU nodes unavailable",
                    start: date("2026-09-29T05:00:00Z"), end: date("2026-12-04T17:00:00Z"),
                    url: URL(string: "https://status.cscs.ch/scheduled-events/bcaec9d1-3739-4560-b03c-2a7343439645"))
            ])
        #expect(bristen.isInMaintenance(at: savedXML))
        #expect(bristen.news.map(\.title) == ["Announcement: Upcoming per-user quotas on iopsstor /scratch"])
        #expect(bristen.health == nil)
    }

    @Test func keepsARunningMaintenanceAndDropsItWhenOver() throws {
        let during = date("2026-11-18T08:00:00Z")
        let clariden = try format.parse(siteFixtures("cscs"), for: cluster("Clariden"), now: during)
        #expect(
            clariden.maintenances == [
                Maintenance(
                    title: "Clariden Monthly Maintenance - Wednesday 18 November 2026",
                    start: date("2026-11-18T07:00:00Z"), end: date("2026-11-18T15:00:00Z"),
                    url: URL(string: "https://status.cscs.ch/scheduled-events/8a0ae84f-7fb5-4708-8633-9ee3c6b30be8"))
            ])
        #expect(clariden.isInMaintenance(at: during))
        let after = try format.parse(siteFixtures("cscs"), for: cluster("Clariden"), now: date("2026-11-18T15:00:00Z"))
        #expect(after.maintenances.isEmpty)
    }

    @Test func findsSäntisWrittenWithoutItsUmlaut() throws {
        let during = date("2026-10-02T09:00:00Z")
        let säntis = try format.parse(siteFixtures("cscs"), for: cluster("Säntis"), now: during)
        // The one that is running, then the next one, which was already announced.
        #expect(
            säntis.maintenances.map(\.title) == [
                "Clariden, Daint and Santis – Hot patch",
                "Scheduled Maintenance: Säntis Monthly Maintenance: Wednesday 18 November 2026",
            ])
        #expect(säntis.maintenances.first?.end == date("2026-10-03T10:00:00Z"))
    }

    @Test func readsTheWindowFromTheText() {
        let sameDay = OneUptimeFormat.window("Scheduled from Wed, 18 Nov 2026 07:00 to 15:00 UTC.\n\nMore text")
        #expect(sameDay?.start == date("2026-11-18T07:00:00Z"))
        #expect(sameDay?.end == date("2026-11-18T15:00:00Z"))
        let twoDays = OneUptimeFormat.window("Scheduled from Fri, 02 Oct 2026 08:00 UTC to Sat, 03 Oct 2026 10:00 UTC.")
        #expect(twoDays?.start == date("2026-10-02T08:00:00Z"))
        #expect(twoDays?.end == date("2026-10-03T10:00:00Z"))
        #expect(OneUptimeFormat.window("We will update the kernel.") == nil)
        #expect(OneUptimeFormat.window("Scheduled from Wed, 18 Nov 2026 15:00 to 07:00 UTC.") == nil)
    }

    /// The formatter as it was when every date had its own, which says what the shared one must read.
    private func readWithNewFormatter(_ string: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: string)
    }

    @Test func readsEveryDateOfTheFeed() throws {
        let document = try #require(try siteFixtures("cscs").first)
        let dates = try XMLFeed(document, root: "rss", item: "item").items.map { try #require($0["pubDate"]) }
        #expect(dates.count == 112)
        for text in dates {
            let read = try #require(OneUptimeFormat.date(text))
            #expect(read == readWithNewFormatter(text), "\(text)")
        }
    }

    /// One after the other and in this order, so a time zone read before must not stay behind.
    @Test func readsDatesInOtherTimeZones() {
        let expected = [
            ("Wed, 25 Nov 2026 06:57:59 PST", "2026-11-25T14:57:59Z"),
            ("Wed, 25 Nov 2026 06:57:59 GMT", "2026-11-25T06:57:59Z"),
            ("Wed, 25 Nov 2026 06:57:59 +0100", "2026-11-25T05:57:59Z"),
            ("Wed, 25 Nov 2026 06:57:59 UTC", "2026-11-25T06:57:59Z"),
            ("Fri, 03 Jul 2026 14:36:00 EDT", "2026-07-03T18:36:00Z"),
            ("Fri, 03 Jul 2026 14:36:00 GMT", "2026-07-03T14:36:00Z"),
        ]
        for (text, instant) in expected { #expect(OneUptimeFormat.date(text) == date(instant), "\(text)") }
    }

    @Test(arguments: [
        "", "soon", "Wed, 25 Nov 2026 06:57:59", "Wed, 25 Nov 2026 06:57:59 XYZ", "Wed, 25 Nov 2026 06:57 GMT",
        "Wed, 25 Nov 2026 06:57:59 GMT and more", "Tue, 31 Feb 2026 06:57:59 GMT", "Wed, 25 Nov 2026 24:00:00 GMT",
    ])
    func rejectsWhatIsNotADate(text: String) {
        #expect(OneUptimeFormat.date(text) == nil)
        #expect(readWithNewFormatter(text) == nil)
    }

    /// Whatever the formatter of the feed is lenient about, sharing it changes nothing.
    @Test(arguments: [
        "Thu, 25 Nov 2026 06:57:59 GMT", "Wed, 25 Nov 26 06:57:59 GMT", "Wednesday, 25 November 2026 06:57:59 GMT",
        "Wed, 5 Nov 2026 6:57:59 GMT", "wed, 25 nov 2026 06:57:59 gmt", " Wed, 25 Nov 2026 06:57:59 GMT ",
        "Wed,  25 Nov 2026  06:57:59  GMT", "Wed, 25 Nov 2026 06:57:59 CET", "Wed, 25 Nov 2026 06:57:59 GMT+1",
        "Wed, 25 Nov 2026 23:59:60 GMT", "25 Nov 2026 06:57:59 GMT",
    ])
    func readsUnusualDatesAsANewFormatterDoes(text: String) {
        #expect(OneUptimeFormat.date(text) == readWithNewFormatter(text))
    }

    /// Without a window in its text, a maintenance starts when its item is dated and has no end.
    @Test func fallsBackToTheDateOfTheItem() throws {
        let document = Data(
            """
            <rss version="2.0"><channel><title>Updates</title>
            <item><title>Scheduled Maintenance: Kernel update</title><description>We will update the kernel.</description>
            <link>https://status.example.org/scheduled-events/1</link><pubDate>Wed, 02 Dec 2026 07:00:00 GMT</pubDate></item>
            <item><title>Incident: No date</title><pubDate>soon</pubDate></item>
            </channel></rss>
            """.utf8)
        let status = try format.parse(document, for: Cluster(name: "All", site: "cscs", match: []), now: savedXML)
        #expect(
            status.maintenances == [
                Maintenance(
                    title: "Kernel update", start: date("2026-12-02T07:00:00Z"),
                    url: URL(string: "https://status.example.org/scheduled-events/1"))
            ])
        #expect(status.news.isEmpty)
    }
}
