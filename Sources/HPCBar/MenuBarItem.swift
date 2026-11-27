import AppKit
import HPCBarCore
import SwiftUI

/// What the menu bar item shows right now: an image and, optionally, text beside it.
@MainActor
struct MenuBarContent {
    static let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

    var image: NSImage?
    var text: String
    /// The text is job counts from a check that is no longer recent.
    var textIsStale: Bool
    /// Draw the item dimmed because updates are paused.
    var isPaused: Bool

    init(store: StatusStore) {
        let preferences = store.preferences.menuBar
        let values = store.menuBarValues
        let states = store.clusterStates
        let description = "HPCBar: \(values.state.label)"
        image =
            switch preferences.style {
            case .dots where !states.isEmpty: Self.dots(states, colored: preferences.colored, description: description)
            case .symbols: Self.symbol(values.state, colored: preferences.colored, description: description)
            case .dots, .icon: Self.rack(values.state, colored: preferences.colored, description: description)
            }
        text = MenuBarText.text(for: preferences, values: values, now: store.now)
        textIsStale = preferences.text == .jobs && store.jobCountsAreStale
        // The pause symbol already says it; the other styles have no shape for it and are dimmed.
        isPaused = values.state == .paused && preferences.style != .symbols
    }

    /// The health colours match the dots in the menu. Nil means the plain menu bar tint.
    private static func color(for state: MenuBarState) -> NSColor? {
        switch state {
        case .ok: .systemGreen
        case .maintenance: .systemBlue
        case .degraded: .systemYellow
        case .major: .systemOrange
        case .down: .systemRed
        case .unknown, .paused: nil
        }
    }

    /// Two stacked units with a light on each, drawn here because no system symbol has this
    /// shape. The silhouette is the same in every state: colour, when on, is all that changes.
    private static func rack(_ state: MenuBarState, colored: Bool, description: String) -> NSImage {
        let tint = colored ? color(for: state) : nil
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: false) { _ in
            (tint ?? .black).set()
            for y: CGFloat in [1, 8] {
                let unit = NSBezierPath(
                    roundedRect: NSRect(x: 1, y: y, width: 16, height: 7), xRadius: 2.6, yRadius: 2.6)
                unit.lineWidth = 1.5
                unit.stroke()
                NSBezierPath(ovalIn: NSRect(x: 3.6, y: y + 2.6, width: 1.8, height: 1.8)).fill()
            }
            return true
        }
        image.isTemplate = tint == nil
        image.accessibilityDescription = description
        return image
    }

    /// A different shape per state, so the state reads even without colour. While nothing needs
    /// attention it is the rack.
    private static func symbol(_ state: MenuBarState, colored: Bool, description: String) -> NSImage? {
        let name: String
        switch state {
        case .paused: name = "pause.circle"
        case .down: name = "xmark.octagon.fill"
        case .major, .degraded: name = "exclamationmark.triangle.fill"
        case .maintenance: name = "wrench.and.screwdriver"
        case .ok, .unknown: return rack(state, colored: colored, description: description)
        }
        let image = NSImage(systemSymbolName: name, accessibilityDescription: description)
        guard colored, let tint = color(for: state) else { return image }
        let tinted = image?.withSymbolConfiguration(.init(paletteColors: [tint]))
        tinted?.isTemplate = false
        return tinted
    }

    /// One dot per cluster, in menu order. In colour a ring means "no health information".
    /// Without colour: filled is a problem, a ring is operational, a ring with a centre is
    /// maintenance, and a small dot is "no health information".
    private static func dots(_ all: [MenuBarState], colored: Bool, description: String) -> NSImage {
        let states = Array(all.prefix(MenuBarPreferences.maxDots))
        let (diameter, gap, height): (CGFloat, CGFloat, CGFloat) = (7, 3.5, 18)
        let width = CGFloat(states.count) * (diameter + gap) - gap + 2
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            for (index, state) in states.enumerated() {
                let box = NSRect(
                    x: 1 + CGFloat(index) * (diameter + gap), y: (height - diameter) / 2, width: diameter,
                    height: diameter
                )
                let ring = NSBezierPath(ovalIn: box.insetBy(dx: 0.75, dy: 0.75))
                ring.lineWidth = 1.5
                let centre = NSBezierPath(ovalIn: box.insetBy(dx: diameter / 3, dy: diameter / 3))
                if colored {
                    if let color = color(for: state) {
                        color.setFill()
                        NSBezierPath(ovalIn: box).fill()
                    } else {
                        NSColor.systemGray.setStroke()
                        ring.stroke()
                    }
                } else {
                    NSColor.black.set()
                    switch state {
                    case .degraded, .major, .down: NSBezierPath(ovalIn: box).fill()
                    case .ok: ring.stroke()
                    case .maintenance:
                        ring.stroke()
                        centre.fill()
                    case .unknown, .paused: centre.fill()
                    }
                }
            }
            return true
        }
        image.isTemplate = !colored
        image.accessibilityDescription = description
        return image
    }
}

// MARK: - Settings

struct MenuBarPane: View {
    @Bindable var store: StatusStore

    private var menuBar: Binding<MenuBarPreferences> { $store.preferences.menuBar }

    var body: some View {
        let preferences = store.preferences.menuBar
        Form {
            Section {
                LabeledContent("Preview") { preview }
            }

            Section("Icon") {
                Picker("Show", selection: menuBar.style) {
                    Text("One icon for all clusters").tag(MenuBarPreferences.Style.icon)
                    Text("One icon that changes shape").tag(MenuBarPreferences.Style.symbols)
                    Text("One dot per cluster").tag(MenuBarPreferences.Style.dots)
                }
                Toggle(isOn: menuBar.colored) {
                    Text("Show status with color")
                    Text(
                        "Green operational, blue maintenance, yellow degraded, orange major incident, red unavailable. "
                            + colorOffNote(for: preferences.style)
                    )
                }
            }

            Section {
                Picker("Beside the icon", selection: menuBar.text) {
                    Text("Nothing").tag(MenuBarPreferences.Text.none)
                    Text("Clusters with a problem").tag(MenuBarPreferences.Text.problems)
                    Text("Certificate time left").tag(MenuBarPreferences.Text.certificate)
                    Text("Job counts").tag(MenuBarPreferences.Text.jobs)
                    Text("Custom").tag(MenuBarPreferences.Text.custom)
                }
                if preferences.text == .custom {
                    TextField("Template", text: menuBar.template, prompt: Text(MenuBarPreferences.defaultTemplate))
                        .font(.body.monospaced())
                }
            } header: {
                Text("Text")
            } footer: {
                Text(note(for: preferences.text))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
    }

    /// The item as it looks in the menu bar now, on a strip that stands in for the bar.
    private var preview: some View {
        let content = MenuBarContent(store: store)
        return HStack(spacing: 5) {
            if let image = content.image { Image(nsImage: image) }
            if !content.text.isEmpty {
                Text(content.text)
                    .font(Font(MenuBarContent.font))
                    .foregroundStyle(content.textIsStale ? .secondary : .primary)
            }
        }
        .opacity(content.isPaused ? 0.45 : 1)
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(.quaternary, in: .rect(cornerRadius: 6))
        .accessibilityLabel(content.image?.accessibilityDescription ?? "HPCBar")
    }

    private func colorOffNote(for style: MenuBarPreferences.Style) -> String {
        switch style {
        case .icon: "When off, the icon stays plain and does not show status."
        case .symbols:
            "When off, only the shape shows status: a cross for unavailable, a triangle for an incident, a wrench for maintenance."
        case .dots: "When off, filled dots mark the clusters with a problem."
        }
    }

    private func note(for text: MenuBarPreferences.Text) -> String {
        switch text {
        case .none: "Only the icon is shown."
        case .problems: "The number of clusters that are degraded or worse. Nothing is shown while all are fine."
        case .certificate: "Time until the first SSH certificate expires. Nothing is shown without a certificate."
        case .jobs:
            "Running (R) and queued (PD) jobs across all clusters, from the last time the menu was opened. Jobs are never checked in the background, so the counts are dimmed once they are out of date."
        case .custom:
            "Use " + MenuBarText.tokens.map { "{\($0.name)} for \($0.meaning)" }.joined(separator: ", ")
                + ". Cut off after \(MenuBarPreferences.maxTextLength) characters."
        }
    }
}
