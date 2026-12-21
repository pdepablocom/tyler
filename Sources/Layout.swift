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
        return text + keyName
    }

    /// Keys that type nothing readable are named by their key code, which never depends on
    /// what the system reports as their character (for the arrows it can be nothing at all).
    private static let named: [Int: String] = [
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥", kVK_Space: "Space",
        kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    /// The arrows as a menu's key equivalent wants them.
    private static let menuCharacters: [Int: UInt32] = [
        kVK_UpArrow: 0xF700, kVK_DownArrow: 0xF701, kVK_LeftArrow: 0xF702, kVK_RightArrow: 0xF703,
    ]

    private var keyName: String {
        if let name = Self.named[Int(keyCode)] {
            return name
        }
        return key.isEmpty ? "?" : key.uppercased()
    }

    /// The key as a menu item's key equivalent.
    var menuKey: String {
        if let character = Self.menuCharacters[Int(keyCode)], let scalar = UnicodeScalar(character) {
            return String(Character(scalar))
        }
        return key.lowercased()
    }
}

struct Command: Equatable {
    let id: String
    let title: String
    let action: Action
    /// The shortcut it has until Settings gives it another.
    var shortcut: Shortcut?
    /// The family it is listed under in the library.
    var group = "Yours"
}

/// A position the user drew in Settings.
struct CustomPosition: Codable, Equatable {
    var id: String
    var title: String
    var region: CGRect
}

enum Commands {
    private static func arrow(_ keyCode: Int, _ character: UInt32) -> Shortcut {
        Shortcut(
            keyCode: UInt32(keyCode),
            modifiers: UInt32(controlKey | optionKey),
            key: String(Character(UnicodeScalar(character)!))
        )
    }

    /// A command that takes `columns` of `of` across and `rows` of `over` down, counted from
    /// the top-left.
    private static func part(
        _ id: String, _ title: String, _ group: String,
        columns: ClosedRange<Double>, of count: Double, rows: ClosedRange<Double> = 1...1, over rowCount: Double = 1,
        shortcut: Shortcut? = nil
    ) -> Command {
        let region = CGRect(
            x: (columns.lowerBound - 1) / count, y: (rows.lowerBound - 1) / rowCount,
            width: (columns.upperBound - columns.lowerBound + 1) / count,
            height: (rows.upperBound - rows.lowerBound + 1) / rowCount
        )
        return Command(id: id, title: title, action: .region(region), shortcut: shortcut, group: group)
    }

    /// Every position Tyler comes with. Only the ones in `defaults` start in the menu; the
    /// rest wait in Settings to be added.
    static let library: [Command] = [
        part("first-third", "First Third", "Thirds", columns: 1...1, of: 3),
        part("center-third", "Center Third", "Thirds", columns: 2...2, of: 3),
        part("last-third", "Last Third", "Thirds", columns: 3...3, of: 3),
        part("first-two-thirds", "First Two Thirds", "Thirds", columns: 1...2, of: 3),
        part("center-two-thirds", "Center Two Thirds", "Thirds", columns: 2...5, of: 6),
        part("last-two-thirds", "Last Two Thirds", "Thirds", columns: 2...3, of: 3),

        part("left-half", "Left Half", "Halves", columns: 1...1, of: 2, shortcut: arrow(kVK_LeftArrow, 0xF702)),
        part("center-half", "Center Half", "Halves", columns: 2...3, of: 4),
        part("right-half", "Right Half", "Halves", columns: 2...2, of: 2, shortcut: arrow(kVK_RightArrow, 0xF703)),
        part("top-half", "Top Half", "Halves", columns: 1...1, of: 1, rows: 1...1, over: 2),
        part("bottom-half", "Bottom Half", "Halves", columns: 1...1, of: 1, rows: 2...2, over: 2),

        part("first-fourth", "First Fourth", "Fourths", columns: 1...1, of: 4),
        part("second-fourth", "Second Fourth", "Fourths", columns: 2...2, of: 4),
        part("third-fourth", "Third Fourth", "Fourths", columns: 3...3, of: 4),
        part("last-fourth", "Last Fourth", "Fourths", columns: 4...4, of: 4),
        part("first-three-fourths", "First Three Fourths", "Fourths", columns: 1...3, of: 4),
        part("last-three-fourths", "Last Three Fourths", "Fourths", columns: 2...4, of: 4),

        part("top-left", "Top Left", "Corners", columns: 1...1, of: 2, rows: 1...1, over: 2),
        part("top-right", "Top Right", "Corners", columns: 2...2, of: 2, rows: 1...1, over: 2),
        part("bottom-left", "Bottom Left", "Corners", columns: 1...1, of: 2, rows: 2...2, over: 2),
        part("bottom-right", "Bottom Right", "Corners", columns: 2...2, of: 2, rows: 2...2, over: 2),

        part("top-left-sixth", "Top Left Sixth", "Sixths", columns: 1...1, of: 3, rows: 1...1, over: 2),
        part("top-center-sixth", "Top Center Sixth", "Sixths", columns: 2...2, of: 3, rows: 1...1, over: 2),
        part("top-right-sixth", "Top Right Sixth", "Sixths", columns: 3...3, of: 3, rows: 1...1, over: 2),
        part("bottom-left-sixth", "Bottom Left Sixth", "Sixths", columns: 1...1, of: 3, rows: 2...2, over: 2),
        part("bottom-center-sixth", "Bottom Center Sixth", "Sixths", columns: 2...2, of: 3, rows: 2...2, over: 2),
        part("bottom-right-sixth", "Bottom Right Sixth", "Sixths", columns: 3...3, of: 3, rows: 2...2, over: 2),

        Command(id: "expand", title: "Expand", action: .expand,
                shortcut: arrow(kVK_UpArrow, 0xF700), group: "Sizes"),
        Command(id: "center", title: "Center", action: .center, shortcut: nil, group: "Sizes"),
        part("fill", "Fill", "Sizes", columns: 1...1, of: 1),
        Command(id: "restore", title: "Restore", action: .restore,
                shortcut: arrow(kVK_DownArrow, 0xF701), group: "Sizes"),
    ]

    /// What the menu and the panel hold until Settings changes it, four to a row. Only the
    /// first row has shortcuts, one per arrow; the rest are a repeated arrow or the panel away.
    static let defaults = [
        "left-half", "right-half", "expand", "restore",
        "first-third", "center-third", "last-third", "center",
        "first-two-thirds", "center-two-thirds", "last-two-thirds", "fill",
    ]

    /// Pressing a shortcut again steps along its ring, starting from the command pressed:
    /// the left arrow gives a half, then a third, then two thirds.
    static let rings = [
        ["left-half", "first-third", "first-two-thirds"],
        ["right-half", "last-third", "last-two-thirds"],
        ["expand", "center-third", "center"],
    ]

    /// Opens and closes the panel.
    static let panelShortcut = Shortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey), key: " ")

    /// The library and the positions the user drew.
    static var everything: [Command] {
        library + Settings.shared.customPositions.map {
            Command(id: $0.id, title: $0.title, action: .region($0.region))
        }
    }

    static func find(_ id: String) -> Command? {
        everything.first { $0.id == id }
    }

    /// The commands in the menu, in its order. Only these have a working shortcut.
    static var all: [Command] {
        let everything = everything
        return Settings.shared.enabled.compactMap { id in everything.first { $0.id == id } }
    }

    /// The command that runs on the `step`-th press in a row of `command`'s shortcut.
    static func step(_ step: Int, from command: Command) -> Command {
        guard let ring = rings.first(where: { $0.contains(command.id) }),
              let start = ring.firstIndex(of: command.id)
        else { return command }
        return find(ring[(start + step) % ring.count]) ?? command
    }
}

/// The places an app can take in a workspace: every command but Restore.
enum Positions {
    static var all: [Command] {
        Commands.everything.filter { $0.action != .restore }
    }

    /// The short list a workspace offers: what is in the menu, the positions that are most
    /// useful side by side, and whatever the app has now.
    static func offered(with current: String?) -> [Command] {
        let menu = Settings.shared.enabled
        let wanted = Set(menu + ["first-two-thirds", "last-two-thirds", "fill"] + [current].compactMap { $0 })
        return all.filter { wanted.contains($0.id) }
    }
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
