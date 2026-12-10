import Foundation

/// How the menu bar item looks, edited in the Menu Bar settings pane.
public struct MenuBarPreferences: Codable, Sendable, Equatable {
    public enum Style: String, Codable, Sendable, CaseIterable, Identifiable {
        /// One rack symbol for all clusters together.
        case icon
        /// One symbol whose shape changes with the state: a cross when a cluster is unavailable,
        /// a warning triangle for an incident, a wrench for maintenance.
        case symbols
        /// One dot per shown cluster.
        case dots

        public var id: String { rawValue }
    }

    public enum Text: String, Codable, Sendable, CaseIterable, Identifiable {
        case none, problems, certificate, jobs, custom

        public var id: String { rawValue }
    }

    /// The menu bar is shared with every other app, so the text is cut off here.
    public static let maxTextLength = 40
    public static let maxDots = 8
    public static let defaultTemplate = String(localized: "{running} running · {pending} queued")

    public var style = Style.icon
    /// Whether colour shows the state, or the item stays monochrome and changes shape.
    public var colored = false
    public var text = Text.none
    /// Used when `text` is `.custom`. See `MenuBarText.tokens`.
    public var template = MenuBarPreferences.defaultTemplate

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // An unknown name in a hand-edited file falls back to the default instead of failing.
        style = (try values.decodeIfPresent(String.self, forKey: .style)).flatMap(Style.init) ?? .icon
        colored = try values.decodeIfPresent(Bool.self, forKey: .colored) ?? false
        text = (try values.decodeIfPresent(String.self, forKey: .text)).flatMap(Text.init) ?? .none
        template = try values.decodeIfPresent(String.self, forKey: .template) ?? Self.defaultTemplate
    }
}

/// The facts the menu bar text can be built from.
public struct MenuBarValues: Sendable, Equatable {
    public var state: MenuBarState
    /// Shown clusters.
    public var clusters: Int
    /// Shown clusters that are degraded or worse.
    public var problems: Int
    /// Name of the cluster in the worst state, when one is degraded or worse.
    public var worst: String?
    /// Jobs across all clusters at the last check; nil when no cluster has been checked.
    public var running: Int?
    public var pending: Int?
    /// The certificate that expires first.
    public var certificate: CertificateValidity?

    public init(
        state: MenuBarState = .unknown, clusters: Int = 0, problems: Int = 0, worst: String? = nil,
        running: Int? = nil, pending: Int? = nil, certificate: CertificateValidity? = nil
    ) {
        self.state = state
        self.clusters = clusters
        self.problems = problems
        self.worst = worst
        self.running = running
        self.pending = pending
        self.certificate = certificate
    }
}

/// Builds the text shown beside the menu bar icon.
public enum MenuBarText {
    /// The tokens a custom template can use, with what each stands for.
    public static let tokens: [(name: String, meaning: String)] = [
        ("status", String(localized: "overall status")),
        ("problems", String(localized: "clusters with a problem")),
        ("clusters", String(localized: "clusters shown")),
        ("worst", String(localized: "cluster in the worst state")),
        ("running", String(localized: "running jobs")),
        ("pending", String(localized: "queued jobs")),
        ("cert", String(localized: "time until a certificate expires")),
    ]

    /// Stands in for a token that has no value yet.
    static let missing = "–"

    /// The text for `preferences`; empty when there is nothing worth showing.
    public static func text(for preferences: MenuBarPreferences, values: MenuBarValues, now: Date) -> String {
        switch preferences.text {
        case .none: ""
        case .problems: values.problems > 0 ? String(values.problems) : ""
        case .certificate: certificate(values.certificate, now: now) ?? ""
        case .jobs:
            if let running = values.running, let pending = values.pending { "\(running)R \(pending)PD" } else { "" }
        case .custom: render(preferences.template, values: values, now: now)
        }
    }

    /// Replaces each `{token}` in `template`. Unknown tokens are left as typed, so a typo is visible.
    public static func render(_ template: String, values: MenuBarValues, now: Date) -> String {
        let replaced = template.replacing(/\{(\w+)\}/) { match in
            switch match.1 {
            case "status": values.state.label
            case "problems": String(values.problems)
            case "clusters": String(values.clusters)
            case "worst": values.worst ?? missing
            case "running": values.running.map(String.init) ?? missing
            case "pending": values.pending.map(String.init) ?? missing
            case "cert": certificate(values.certificate, now: now) ?? missing
            default: String(match.0)
            }
        }
        let line = replaced.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(
            in: .whitespaces)
        guard line.count > MenuBarPreferences.maxTextLength else { return line }
        return line.prefix(MenuBarPreferences.maxTextLength - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// "1h 40m", "25m", "2d 3h", or "expired". Nil without a certificate or for one that never expires.
    static func certificate(_ validity: CertificateValidity?, now: Date) -> String? {
        guard case .until(let expiry) = validity else { return nil }
        let minutes = Int(expiry.timeIntervalSince(now) / 60)
        if minutes <= 0 { return String(localized: "expired") }
        let (days, hours) = (minutes / 1440, minutes % 1440 / 60)
        if days > 0 { return String(localized: "\(days)d \(hours)h") }
        if hours > 0 { return String(localized: "\(hours)h \(minutes % 60)m") }
        return String(localized: "\(minutes)m")
    }
}
