import Carbon.HIToolbox
import CoreGraphics

/// Checks of the geometry that need no window and no permission. Run with `Tyler --selftest`.
enum SelfTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ condition: Bool, _ name: String) {
            if !condition {
                failures += 1
                print("FAIL  \(name)")
            }
        }
        func frame(_ id: String, in area: CGRect, gap: CGFloat = 0) -> CGRect {
            if case .region(let region)? = Commands.all.first(where: { $0.id == id })?.action {
                return Geometry.frame(region, in: area, gap: gap)
            }
            check(false, "command \(id) is a region")
            return .zero
        }

        // A 1440 x 900 display with a 25 pt menu bar.
        let area = CGRect(x: 0, y: 25, width: 1440, height: 875)
        check(frame("first-third", in: area) == CGRect(x: 0, y: 25, width: 480, height: 875), "first third")
        check(frame("center-third", in: area) == CGRect(x: 480, y: 25, width: 480, height: 875), "center third")
        check(frame("last-third", in: area) == CGRect(x: 960, y: 25, width: 480, height: 875), "last third")
        check(frame("left-half", in: area) == CGRect(x: 0, y: 25, width: 720, height: 875), "left half")
        check(frame("right-half", in: area) == CGRect(x: 720, y: 25, width: 720, height: 875), "right half")
        check(Geometry.frame(Geometry.centered(0.9), in: area) == CGRect(x: 72, y: 69, width: 1296, height: 787), "expand at 90 %")
        check(Geometry.frame(Geometry.centered(0.6), in: area) == CGRect(x: 288, y: 200, width: 864, height: 525), "center at 60 %")
        check(Geometry.frame(Geometry.centered(1), in: area) == area, "expand at 100 % fills the display")

        // Widths that do not divide evenly still fill the display with no seams, also on a
        // display to the left of the primary one.
        for width in [1000.0, 1512.0, 1727.0, 2064.0, 2560.0, 2880.0, 3441.0] {
            let odd = CGRect(x: -width, y: 0, width: width, height: 1117)
            let a = frame("first-third", in: odd)
            let b = frame("center-third", in: odd)
            let c = frame("last-third", in: odd)
            check(a.minX == odd.minX && a.maxX == b.minX && b.maxX == c.minX && c.maxX == odd.maxX,
                  "thirds fill \(Int(width)) pt")
            let left = frame("left-half", in: odd)
            let right = frame("right-half", in: odd)
            check(left.minX == odd.minX && left.maxX == right.minX && right.maxX == odd.maxX,
                  "halves fill \(Int(width)) pt")
        }

        // A gap leaves the same space around the display and between neighbours.
        for gap in [2.0, 8.0, 24.0] {
            let a = frame("first-third", in: area, gap: gap)
            let b = frame("center-third", in: area, gap: gap)
            let c = frame("last-third", in: area, gap: gap)
            check(a.minX - area.minX == gap && b.minX - a.maxX == gap && c.minX - b.maxX == gap
                && area.maxX - c.maxX == gap && a.minY - area.minY == gap && area.maxY - a.maxY == gap,
                  "a \(Int(gap)) pt gap is even")
        }

        // A saved window comes back as the region it was placed with, and is recognised.
        for gap in [0.0, 8.0] {
            for position in Positions.all {
                guard case .region(let region) = position.action else { continue }
                let placed = Geometry.frame(region, in: area, gap: gap)
                let read = Geometry.region(of: placed, in: area, gap: gap)
                check(Geometry.frame(read, in: area, gap: gap) == placed, "\(position.id) round trip, gap \(Int(gap))")
                // Whatever Settings says Expand and Center are, the match is a position that
                // puts the window in the same place (Expand at 100 % is the same as Fill).
                let match = Settings.shared.position(matching: read).flatMap { Settings.shared.region(for: $0.action) }
                check(match.map { Geometry.frame($0, in: area, gap: gap) } == placed, "\(position.id) recognised, gap \(Int(gap))")
            }
        }
        check(Set(Positions.all.map(\.id)).count == Positions.all.count, "position ids are unique")

        // A window under two others that cover its left 30 % and right 30 % shows 40 %.
        let window = CGRect(x: 0, y: 0, width: 1000, height: 500)
        let covers = [CGRect(x: -50, y: -50, width: 350, height: 600), CGRect(x: 700, y: -50, width: 400, height: 600)]
        check(abs(Geometry.visibleShare(of: window, under: covers) - 0.4) < 0.01, "visible share")
        check(Geometry.visibleShare(of: window, under: []) == 1, "visible share with nothing in front")

        // AppKit to Accessibility coordinates: a 1920 x 1080 display above a 900 pt primary.
        let above = CGRect(x: 0, y: 900, width: 1920, height: 1080)
        check(Geometry.flip(above, primaryHeight: 900) == CGRect(x: 0, y: -1080, width: 1920, height: 1080), "flip a display above")
        check(Geometry.flip(Geometry.flip(above, primaryHeight: 900), primaryHeight: 900) == above, "flip twice")

        check(Set(Commands.all.map(\.id)).count == Commands.all.count, "command ids are unique")
        let keys = Commands.all.compactMap(\.shortcut).map { "\($0.keyCode) \($0.modifiers)" }
        check(Set(keys).count == Commands.all.count, "default shortcuts are unique")
        let left = Commands.all.first { $0.id == "left-half" }?.shortcut
        check(left?.label == "⌃⌥⇧←", "shortcut label")
        check(Shortcut(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(cmdKey | controlKey), key: "k").label == "⌃⌘K", "letter label")

        print(failures == 0 ? "OK  all checks passed" : "\(failures) checks failed")
        return failures == 0
    }
}
