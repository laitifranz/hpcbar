import Foundation

/// An iCalendar file (`.ics`, RFC 5545) whose events are maintenance windows: scheduled
/// maintenance only, no per-service health.
///
/// Only what a maintenance needs is read: each event's `SUMMARY`, `DTSTART`, `DTEND` and `URL`.
/// A repeating event is read as its first occurrence, and one without `DTEND` has no end.
public struct ICalendarFormat: FeedFormat {
    public let summary = String(localized: "Scheduled maintenance")
    public let matchTarget = String(localized: "maintenance titles")
    public let emptyText = String(localized: "No maintenance scheduled")

    public init() {}

    public func parse(_ documents: [Data], for cluster: Cluster, now: Date) throws -> ClusterStatus {
        let calendar = try Calendar(documents.document())
        let maintenances = calendar.events
            .filter { $0.status?.uppercased() != "CANCELLED" && cluster.matches($0.title) }
            .compactMap { event -> Maintenance? in
                guard let start = event.start else { return nil }
                guard (event.end ?? start) > now else { return nil }
                return Maintenance(title: event.title, start: start, end: event.end, url: event.url)
            }
            .sorted { $0.start < $1.start }
        return ClusterStatus(maintenances: maintenances, fetchedAt: now)
    }

    struct Event {
        var title = ""
        var start: Date?
        var end: Date?
        var url: URL?
        var status: String?
    }

    /// The events of a calendar, with their times as moments.
    struct Calendar {
        var events: [Event] = []

        init(_ document: Data) throws {
            let lines = Self.lines(of: String(decoding: document, as: UTF8.self))
            guard lines.first?.uppercased() == "BEGIN:VCALENDAR" else {
                throw FeedError(message: String(localized: "The feed is not a valid calendar"))
            }
            // A time without a zone of its own is in the calendar's, when it names one.
            var zone = TimeZone.gmt
            var event: Event?
            // Events hold alarms, and the calendar holds time zone rules: both have lines
            // named like an event's, so only lines directly inside an event are read.
            var nested = 0
            for line in lines {
                guard let property = Property(line) else { continue }
                switch (property.name, property.value.uppercased()) {
                case ("BEGIN", "VEVENT"): event = Event()
                case ("END", "VEVENT"):
                    if let event { events.append(event) }
                    event = nil
                case ("BEGIN", _) where event != nil: nested += 1
                case ("END", _) where event != nil: nested = max(0, nested - 1)
                case ("X-WR-TIMEZONE", _) where event == nil:
                    zone = TimeZone(identifier: property.value) ?? zone
                default:
                    guard nested == 0 else { continue }
                    switch property.name {
                    case "SUMMARY": event?.title = Self.text(property.value)
                    case "DTSTART": event?.start = Self.date(property, calendarZone: zone)
                    case "DTEND": event?.end = Self.date(property, calendarZone: zone)
                    case "URL": event?.url = URL(string: property.value)
                    case "STATUS": event?.status = property.value
                    default: break
                    }
                }
            }
        }

        /// The lines of the file with folded ones joined: a line that starts with a space or a
        /// tab continues the one before it.
        static func lines(of text: String) -> [String] {
            var lines: [String] = []
            for line in text.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline) {
                if let first = line.first, first == " " || first == "\t", !lines.isEmpty {
                    lines[lines.count - 1] += line.dropFirst()
                } else {
                    lines.append(String(line))
                }
            }
            return lines
        }

        /// Undoes the escaping of a text value: `\,` `\;` `\\` and `\n`.
        static func text(_ value: String) -> String {
            var result = ""
            var escaped = false
            for character in value {
                if escaped {
                    result.append(character == "n" || character == "N" ? " " : character)
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else {
                    result.append(character)
                }
            }
            return result.trimmingCharacters(in: .whitespaces)
        }

        /// `20261215T070000Z` is UTC, `20261215T080000` is wall-clock time in the property's
        /// `TZID`, or the calendar's zone without one, and `20261215` is the start of that day.
        static func date(_ property: Property, calendarZone: TimeZone) -> Date? {
            let value = property.value
            let digits = value.prefix { $0.isNumber }
            guard digits.count == 8 else { return nil }
            var time = "00:00:00"
            let rest = value.dropFirst(8)
            if rest.first == "T" {
                let clock = rest.dropFirst().prefix { $0.isNumber }
                guard clock.count == 6 else { return nil }
                time = "\(clock.prefix(2)):\(clock.dropFirst(2).prefix(2)):\(clock.suffix(2))"
            }
            let local = "\(digits.prefix(4))-\(digits.dropFirst(4).prefix(2))-\(digits.suffix(2))T\(time)"
            if value.hasSuffix("Z") { return parseUTCDate(local) }
            let zone = property.parameters["TZID"].flatMap { TimeZone(identifier: $0) } ?? calendarZone
            return parseLocalDate(local, in: zone)
        }
    }

    /// One line: `DTSTART;TZID=Europe/Rome:20261215T080000` has the name `DTSTART`, the
    /// parameter `TZID` and the value after the colon.
    struct Property {
        var name: String
        var parameters: [String: String] = [:]
        var value: String

        init?(_ line: String) {
            // A parameter may quote a value that holds a colon, so the first colon outside
            // quotes ends the name and its parameters.
            var quoted = false
            guard
                let colon = line.firstIndex(where: {
                    if $0 == "\"" { quoted.toggle() }
                    return $0 == ":" && !quoted
                })
            else { return nil }
            let head = line[..<colon].split(separator: ";")
            guard let name = head.first else { return nil }
            self.name = name.uppercased()
            value = String(line[line.index(after: colon)...])
            for parameter in head.dropFirst() {
                let parts = parameter.split(separator: "=", maxSplits: 1)
                guard parts.count == 2 else { continue }
                parameters[parts[0].uppercased()] = parts[1].trimmingCharacters(in: ["\""])
            }
        }
    }
}
