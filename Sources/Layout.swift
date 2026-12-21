import AppKit
import Carbon.HIToolbox

enum Action: Equatable {
    /// A part of the screen, as fractions of its usable area measured from the top-left.
    case region(CGRect)
    /// Almost the whole screen, centred. How much is set in Settings.
    case expand
    /// A smaller window in the middle of the screen. How small is set in Settings.
    case center
    case restore
}

/// A key with its modifiers, as Carbon's hot keys want them.
struct Shortcut: Equatable, Codable {
    var keyCode: UInt32
    /// Carbon modifier bits: `controlKey`, `optionKey`, `shiftKey`, `cmdKey`.
    var modifiers: UInt32
    /// What the key types with no modifiers held, to show it: "a", or the arrow's own character.
    var key: String

    /// Two shortcuts are the same keys even when their characters were read differently.
    func matches(_ other: Shortcut) -> Bool {
        keyCode == other.keyCode && modifiers == other.modifiers
    }

    /// The same modifiers as AppKit names them, for a menu item's key equivalent.
    var modifierFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
        if modifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
        if modifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
        if modifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
        return flags
    }

    var label: String {
        var text = ""
        if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
        return text + Self.name(of: key)
    }

    private static func name(of key: String) -> String {
        guard let value = key.unicodeScalars.first?.value else { return "?" }
        switch value {
        case 0xF700: return "↑"
        case 0xF701: return "↓"
        case 0xF702: return "←"
        case 0xF703: return "→"
        case 0x03, 0x0D: return "↩"
        case 0x09: return "⇥"
        case 0x20: return "Space"
        case 0x08, 0x7F: return "⌫"
        case 0xF728: return "⌦"
        case 0xF704...0xF70F: return "F\(value - 0xF703)"
        default: return key.uppercased()
        }
    }
}

struct Command {
    let id: String
    let title: String
    let action: Action
    /// The shortcut it has until Settings gives it another.
    let shortcut: Shortcut?
}

enum Commands {
    private static func arrow(_ keyCode: Int, _ character: UInt32, shift: Bool = false) -> Shortcut {
        Shortcut(
            keyCode: UInt32(keyCode),
            modifiers: UInt32(controlKey | optionKey | (shift ? shiftKey : 0)),
            key: String(Character(UnicodeScalar(character)!))
        )
    }

    private static func column(_ index: Double, of count: Double) -> Action {
        .region(CGRect(x: index / count, y: 0, width: 1 / count, height: 1))
    }

    /// In the order of the menu's grid, four to a row: thirds on the plain arrows, and the
    /// same arrows with Shift for halves and sizes.
    static let all: [Command] = [
        Command(id: "first-third", title: "First Third", action: column(0, of: 3),
                shortcut: arrow(kVK_LeftArrow, 0xF702)),
        Command(id: "center-third", title: "Center Third", action: column(1, of: 3),
                shortcut: arrow(kVK_UpArrow, 0xF700)),
        Command(id: "last-third", title: "Last Third", action: column(2, of: 3),
                shortcut: arrow(kVK_RightArrow, 0xF703)),
        Command(id: "restore", title: "Restore", action: .restore,
                shortcut: arrow(kVK_DownArrow, 0xF701)),
        Command(id: "left-half", title: "Left Half", action: column(0, of: 2),
                shortcut: arrow(kVK_LeftArrow, 0xF702, shift: true)),
        Command(id: "right-half", title: "Right Half", action: column(1, of: 2),
                shortcut: arrow(kVK_RightArrow, 0xF703, shift: true)),
        Command(id: "expand", title: "Expand", action: .expand,
                shortcut: arrow(kVK_UpArrow, 0xF700, shift: true)),
        Command(id: "center", title: "Center", action: .center,
                shortcut: arrow(kVK_DownArrow, 0xF701, shift: true)),
    ]
}

/// A place an app can take in a workspace: every command but Restore, and a few more that
/// are useful side by side with another window.
struct Position {
    let id: String
    let title: String
    let action: Action
}

enum Positions {
    static let all: [Position] = {
        func command(_ id: String) -> Position {
            let command = Commands.all.first { $0.id == id }!
            return Position(id: command.id, title: command.title, action: command.action)
        }
        func columns(_ id: String, _ title: String, from start: Double, to end: Double) -> Position {
            Position(id: id, title: title, action: .region(CGRect(x: start, y: 0, width: end - start, height: 1)))
        }
        return [
            command("first-third"), command("center-third"), command("last-third"),
            columns("first-two-thirds", "First Two Thirds", from: 0, to: 2.0 / 3),
            columns("last-two-thirds", "Last Two Thirds", from: 1.0 / 3, to: 1),
            command("left-half"), command("right-half"),
            command("expand"), command("center"),
            columns("fill", "Fill", from: 0, to: 1),
        ]
    }()
}

/// One app of a workspace and where its window goes.
struct Placement: Codable, Equatable, Identifiable {
    var id = UUID()
    var bundleID: String
    var name: String
    /// The id of a `Position`. Nil keeps the window exactly where it was saved, in `region`.
    var position: String?
    var region: CGRect
}

/// A set of apps, each in its place, applied together.
struct Workspace: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var placements: [Placement]
    var shortcut: Shortcut?
}

enum Geometry {
    /// The frame of `region` inside `area`, with `gap` points between neighbouring windows
    /// and around the screen. Each edge is rounded on its own, so neighbours share the same
    /// edge and never leave a one-pixel seam.
    static func frame(_ region: CGRect, in area: CGRect, gap: CGFloat = 0) -> CGRect {
        let half = gap / 2
        let inner = area.insetBy(dx: half, dy: half)
        let x0 = (inner.minX + region.minX * inner.width + half).rounded()
        let x1 = (inner.minX + region.maxX * inner.width - half).rounded()
        let y0 = (inner.minY + region.minY * inner.height + half).rounded()
        let y1 = (inner.minY + region.maxY * inner.height - half).rounded()
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    /// The opposite of `frame`: the region a window at `frame` takes of `area`.
    static func region(of frame: CGRect, in area: CGRect, gap: CGFloat = 0) -> CGRect {
        let half = gap / 2
        let inner = area.insetBy(dx: half, dy: half)
        func unit(_ value: CGFloat) -> CGFloat { min(max(value, 0), 1) }
        let x0 = unit((frame.minX - half - inner.minX) / inner.width)
        let x1 = unit((frame.maxX + half - inner.minX) / inner.width)
        let y0 = unit((frame.minY - half - inner.minY) / inner.height)
        let y1 = unit((frame.maxY + half - inner.minY) / inner.height)
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    /// How much of `rect` shows with `others` in front of it, from 0 to 1. It samples a grid
    /// of points, which is plenty to tell a window in use from one buried under the rest.
    static func visibleShare(of rect: CGRect, under others: [CGRect]) -> CGFloat {
        let steps = 10
        var visible = 0
        for row in 0..<steps {
            for column in 0..<steps {
                let point = CGPoint(
                    x: rect.minX + (CGFloat(column) + 0.5) / CGFloat(steps) * rect.width,
                    y: rect.minY + (CGFloat(row) + 0.5) / CGFloat(steps) * rect.height
                )
                if !others.contains(where: { $0.contains(point) }) {
                    visible += 1
                }
            }
        }
        return CGFloat(visible) / CGFloat(steps * steps)
    }

    /// A region in the middle of the screen that takes `share` of its width and height.
    static func centered(_ share: Double) -> CGRect {
        CGRect(x: (1 - share) / 2, y: (1 - share) / 2, width: share, height: share)
    }

    /// AppKit measures from the bottom-left of the primary display; the Accessibility API
    /// measures from its top-left. The same formula converts in both directions.
    static func flip(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let i = a.intersection(b)
        return i.isNull ? 0 : i.width * i.height
    }
}
