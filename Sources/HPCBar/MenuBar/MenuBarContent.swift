import AppKit
import HPCBarCore

/// What the menu bar item shows right now: an image and, optionally, text beside it.
@MainActor
struct MenuBarContent {
    static let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

    /// Everything the image is drawn from. Two contents whose looks are equal have the same image.
    struct Look: Equatable {
        var style: MenuBarPreferences.Style
        var colored: Bool
        /// All clusters together, and each on its own in menu order.
        var state: MenuBarState
        var states: [MenuBarState]
    }

    var look: Look
    var text: String
    /// The text is job counts from a check that is no longer recent.
    var textIsStale: Bool
    /// Draw the item dimmed because updates are paused.
    var isPaused: Bool

    init(store: StatusStore) {
        let preferences = store.preferences.menuBar
        let values = store.menuBarValues
        let states = store.clusterStates
        look = Look(
            style: preferences.style, colored: preferences.colored, state: values.state,
            // Only the dots show the clusters one by one.
            states: preferences.style == .dots ? Array(states.prefix(MenuBarPreferences.maxDots)) : []
        )
        text = MenuBarText.text(for: preferences, values: values, now: store.now)
        textIsStale = preferences.text == .jobs && store.jobCountsAreStale
        // The pause symbol already says it; the other styles have no shape for it and are dimmed.
        isPaused = values.state == .paused && preferences.style != .symbols
    }

    /// Drawn on request, so that a content which turns out to look like the one already in the
    /// menu bar costs no drawing.
    var image: NSImage? {
        let description = "HPCBar: \(look.state.label)"
        return switch look.style {
        case .dots where !look.states.isEmpty: Self.dots(look.states, colored: look.colored, description: description)
        case .symbols: Self.symbol(look.state, colored: look.colored, description: description)
        case .dots, .icon: Self.rack(look.state, colored: look.colored, description: description)
        }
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

    /// An upright server tower: a status light on top and two drive slots under it, drawn here
    /// because no system symbol has this shape. It stands on its narrow side to take little
    /// room across the menu bar. The silhouette is the same in every state: colour, when on, is
    /// all that changes.
    private static func rack(_ state: MenuBarState, colored: Bool, description: String) -> NSImage {
        let tint = colored ? color(for: state) : nil
        // Drawn on a 10 by 16 grid and scaled down to sit like the system symbols.
        let scale: CGFloat = 0.95
        let image = NSImage(size: NSSize(width: 10 * scale, height: 16 * scale), flipped: false) { _ in
            let transform = NSAffineTransform()
            transform.scale(by: scale)
            transform.concat()
            (tint ?? .black).set()
            let body = NSBezierPath(
                roundedRect: NSRect(x: 1, y: 1, width: 8, height: 14), xRadius: 2.4, yRadius: 2.4)
            body.lineWidth = 1.5
            body.stroke()
            NSBezierPath(ovalIn: NSRect(x: 3.8, y: 10.2, width: 2.4, height: 2.4)).fill()
            for y: CGFloat in [4.2, 6.8] {
                let slot = NSBezierPath()
                slot.move(to: NSPoint(x: 3.5, y: y))
                slot.line(to: NSPoint(x: 6.5, y: y))
                slot.lineWidth = 1.3
                slot.lineCapStyle = .round
                slot.stroke()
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
    private static func dots(_ states: [MenuBarState], colored: Bool, description: String) -> NSImage {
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
