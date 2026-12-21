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
            if case .region(let region)? = Commands.find(id)?.action {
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

        check(Set(Commands.library.map(\.id)).count == Commands.library.count, "command ids are unique")
        let keys = Commands.library.compactMap(\.shortcut).map { "\($0.keyCode) \($0.modifiers)" }
        check(Set(keys).count == keys.count && keys.count == 4, "four default shortcuts, all different")
        check(Commands.defaults.allSatisfy { id in Commands.library.contains { $0.id == id } }, "every default command exists")
        check(Commands.defaults.prefix(4).allSatisfy { id in Commands.find(id)?.shortcut != nil },
              "the first row of the menu has the shortcuts")
        check(Commands.rings.allSatisfy { ring in Commands.find(ring[0])?.shortcut != nil }, "every ring starts on a shortcut")
        check(Commands.rings.joined().allSatisfy { id in Commands.library.contains { $0.id == id } }, "rings name real commands")

        // The library's fractions.
        check(frame("first-two-thirds", in: area) == CGRect(x: 0, y: 25, width: 960, height: 875), "first two thirds")
        check(frame("center-two-thirds", in: area) == CGRect(x: 240, y: 25, width: 960, height: 875), "center two thirds")
        check(frame("last-three-fourths", in: area) == CGRect(x: 360, y: 25, width: 1080, height: 875), "last three fourths")
        check(frame("center-half", in: area) == CGRect(x: 360, y: 25, width: 720, height: 875), "center half")
        check(frame("bottom-right", in: area).origin == CGPoint(x: 720, y: 463), "bottom right")
        check(frame("top-center-sixth", in: area) == CGRect(x: 480, y: 25, width: 480, height: 438), "top center sixth")

        // Pressing a shortcut again walks its ring and comes back.
        if let half = Commands.find("left-half"), let third = Commands.find("first-third") {
            check(Commands.step(0, from: half).id == "left-half" && Commands.step(1, from: half).id == "first-third"
                && Commands.step(2, from: half).id == "first-two-thirds" && Commands.step(3, from: half).id == "left-half",
                  "ring from a half")
            check(Commands.step(1, from: third).id == "first-two-thirds" && Commands.step(2, from: third).id == "left-half",
                  "ring from a third")
        }
        if let expand = Commands.find("expand"), let fill = Commands.find("fill") {
            check(Commands.step(1, from: expand).id == "center-third" && Commands.step(2, from: expand).id == "center",
                  "ring from Expand")
            check(Commands.step(4, from: fill).id == "fill", "a command outside a ring stays")
        }

        // A drag in the drawing sheet covers whole cells of its 12 by 6 grid.
        let sheet = CGSize(width: 384, height: 240)
        check(PositionEditor.region(from: CGPoint(x: 5, y: 5), to: CGPoint(x: 250, y: 235), in: sheet)
            == CGRect(x: 0, y: 0, width: 8.0 / 12, height: 1), "drawing two thirds")
        check(PositionEditor.region(from: CGPoint(x: 380, y: 230), to: CGPoint(x: 200, y: 130), in: sheet)
            == CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5), "drawing backwards")

        // An arrow recorded with no character still shows its arrow.
        check(Shortcut(keyCode: UInt32(kVK_RightArrow), modifiers: UInt32(controlKey | optionKey | shiftKey), key: "").label == "⌃⌥⇧→",
              "arrow label without a character")
        check(Shortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(cmdKey), key: " ").label == "⌘Space", "space label")

        let left = Commands.find("left-half")?.shortcut
        check(left?.label == "⌃⌥←", "shortcut label")
        check(Commands.panelShortcut.label == "⌃⌥Space", "panel shortcut label")
        check(Shortcut(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(cmdKey | controlKey), key: "k").label == "⌃⌘K", "letter label")

        print(failures == 0 ? "OK  all checks passed" : "\(failures) checks failed")
        return failures == 0
    }
}
