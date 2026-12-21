import AppKit
import ApplicationServices

final class WindowMover {
    private struct Memory {
        let window: AXUIElement
        var original: CGRect
        var placed: CGRect
    }

    /// Where each window was before its first tile, for Restore.
    private var memory: [Memory] = []
    /// The last command run, to tell a shortcut pressed again on the same window.
    private var last: (window: AXUIElement, command: String, step: Int, placed: CGRect)?
    /// Places the apps of a workspace that were still opening when it was applied.
    private var pending: Timer?

    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the system dialog that sends the user to Privacy & Security > Accessibility.
    static func askForAccess() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Runs a command on the window in front. The text says what happened, for `Tyler <command>`
    /// in a terminal; shortcuts and the menu ignore it and beep when nothing can be done.
    @discardableResult
    func run(_ command: Command, askForAccess: Bool = true) -> String {
        guard Self.isTrusted else {
            if askForAccess {
                Self.askForAccess()
            }
            return "no Accessibility access"
        }
        let result = perform(command)
        if !result.moved {
            NSSound.beep()
        }
        return result.text
    }

    private func perform(_ pressed: Command) -> (moved: Bool, text: String) {
        // Tyler's Settings window has one size. It is also in front right after a shortcut is
        // recorded, with the keys still held, and must not jump away then. No beep either.
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return (true, "Tyler's own window is left alone")
        }
        guard let window = focusedWindow(), let current = frame(of: window) else {
            return (false, "no window in front")
        }
        guard !bool(window, "AXFullScreen") else {
            return (false, "the window is full screen")
        }
        let app = NSWorkspace.shared.frontmostApplication?.localizedName ?? "window"

        // The same shortcut again, on a window still where it was left: the next size.
        var step = 0
        if Settings.shared.cycles, let last, last.command == pressed.id,
           CFEqual(last.window, window), near(last.placed, current) {
            step = last.step + 1
        }
        let command = Commands.step(step, from: pressed)

        switch command.action {
        case .restore:
            last = nil
            guard let i = memoryIndex(of: window) else {
                return (false, "nothing to restore")
            }
            setFrame(memory[i].original, of: window)
            memory.remove(at: i)
            return (true, "\(app): \(describe(current)) -> \(describe(frame(of: window) ?? .zero))")

        case .region, .expand, .center:
            guard let region = Settings.shared.region(for: command.action), let area = visibleArea(for: current) else {
                return (false, "no display")
            }
            let target = Geometry.frame(region, in: area, gap: Settings.shared.gap)
            remember(window, at: current)
            setFrame(target, of: window)
            // Some apps settle on a slightly different frame (minimum sizes, Terminal's grid).
            let placed = frame(of: window) ?? target
            if let i = memoryIndex(of: window) {
                memory[i].placed = placed
            }
            last = (window, pressed.id, step, placed)
            return (true, "\(app): \(command.title), \(describe(current)) -> \(describe(placed)), asked for \(describe(target))")
        }
    }

    private func describe(_ rect: CGRect) -> String {
        "\(Int(rect.minX)),\(Int(rect.minY)) \(Int(rect.width))x\(Int(rect.height))"
    }

    // MARK: - Restore memory

    private func memoryIndex(of window: AXUIElement) -> Int? {
        memory.firstIndex { CFEqual($0.window, window) }
    }

    /// Keeps the frame the window had before we first moved it. If the user has moved it by
    /// hand since our last tile, that new frame becomes the one to restore.
    private func remember(_ window: AXUIElement, at current: CGRect) {
        if let i = memoryIndex(of: window) {
            if !near(memory[i].placed, current) {
                memory[i].original = current
            }
        } else {
            memory.append(Memory(window: window, original: current, placed: current))
            if memory.count > 50 {
                memory.removeFirst()
            }
        }
    }

    private func near(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 2 && abs(a.minY - b.minY) < 2
            && abs(a.width - b.width) < 2 && abs(a.height - b.height) < 2
    }

    // MARK: - Workspaces

    /// The windows in use on the screen in front, as placements: one per app, front to back.
    /// Windows buried under others are left out. It reads the window list, so it needs no
    /// Accessibility access.
    func capture() -> [Placement] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return [] }
        let own = ProcessInfo.processInfo.processIdentifier
        var above: [CGRect] = []
        var taken: Set<pid_t> = []
        var area: CGRect?
        var placements: [Placement] = []
        for info in list {
            guard info[kCGWindowLayer as String] as? Int == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != own,
                  let dictionary = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dictionary as CFDictionary),
                  bounds.width >= 200, bounds.height >= 150,
                  let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
                  let bundleID = app.bundleIdentifier
            else { continue }
            let visible = Geometry.visibleShare(of: bounds, under: above)
            above.append(bounds)
            guard !taken.contains(pid), visible >= 0.25 else { continue }
            // The screen of the first window decides which screen is being saved.
            if area == nil {
                area = visibleArea(for: bounds)
            }
            guard let area, Geometry.overlap(bounds, area) >= bounds.width * bounds.height / 2 else { continue }
            taken.insert(pid)
            let region = Geometry.region(of: bounds, in: area, gap: Settings.shared.gap)
            placements.append(Placement(
                bundleID: bundleID, name: app.localizedName ?? bundleID,
                position: Settings.shared.position(matching: region)?.id, region: region
            ))
        }
        return placements
    }

    /// Puts every app of the workspace in its place on the screen in use. Apps that are closed
    /// are opened and placed once they have a window. The text says what happened to each.
    @discardableResult
    func apply(_ workspace: Workspace, askForAccess: Bool = true) -> String {
        guard Self.isTrusted else {
            if askForAccess {
                Self.askForAccess()
            }
            return "no Accessibility access"
        }
        guard let area = currentArea() else {
            NSSound.beep()
            return "no display"
        }
        pending?.invalidate()
        var waiting: [Placement] = []
        var report: [String] = []
        // Back to front, so the first app of the list ends up in front.
        for placement in workspace.placements.reversed() {
            if let text = place(placement, in: area) {
                report.insert(text, at: 0)
            } else if open(placement) {
                waiting.append(placement)
                report.insert("\(placement.name): opening", at: 0)
            } else {
                report.insert("\(placement.name): not installed", at: 0)
            }
        }
        if !waiting.isEmpty {
            wait(for: waiting, in: area)
        }
        return "\(workspace.name): " + report.joined(separator: "; ")
    }

    /// Nil when the app is not running or has no window yet.
    private func place(_ placement: Placement, in area: CGRect) -> String? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: placement.bundleID)
            .first(where: { !$0.isTerminated }) else { return nil }
        if app.isHidden {
            app.unhide()
        }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        // An app that is still starting can take seconds to answer; do not wait for it here.
        AXUIElementSetMessagingTimeout(element, 0.5)
        guard let window = standardWindow(of: element) else { return nil }
        if bool(window, kAXMinimizedAttribute) {
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        guard !bool(window, "AXFullScreen") else {
            return "\(placement.name): full screen, left alone"
        }
        guard let current = frame(of: window) else { return nil }
        let target = Geometry.frame(Settings.shared.region(for: placement), in: area, gap: Settings.shared.gap)
        remember(window, at: current)
        setFrame(target, of: window)
        let placed = frame(of: window) ?? target
        if let i = memoryIndex(of: window) {
            memory[i].placed = placed
        }
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(element, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        return "\(placement.name) -> \(describe(placed))"
    }

    /// Opens the app, or asks one that is running without windows for a new one.
    private func open(_ placement: Placement) -> Bool {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: placement.bundleID) else {
            return false
        }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        return true
    }

    /// Tries twice a second, for up to fifteen seconds, to place the apps that were opening.
    /// Each one is placed a second time on the next try, because many apps move their first
    /// window back to where they last had it right after showing it.
    private func wait(for placements: [Placement], in area: CGRect) {
        var waiting = placements
        var settling: [Placement] = []
        var tries = 0
        pending = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            tries += 1
            for placement in settling {
                _ = self.place(placement, in: area)
            }
            settling = waiting.filter { self.place($0, in: area) != nil }
            waiting.removeAll { placed in settling.contains { $0.id == placed.id } }
            if (waiting.isEmpty && settling.isEmpty) || tries >= 30 {
                timer.invalidate()
            }
        }
    }

    /// The app's main window if it is an ordinary one, or else its first ordinary window.
    private func standardWindow(of app: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement]
        else { return nil }
        let standard = windows.filter { window in
            var subrole: CFTypeRef?
            AXUIElementCopyAttributeValue(window, kAXSubroleAttribute as CFString, &subrole)
            return subrole as? String == kAXStandardWindowSubrole as String
        }
        if let main = element(app, kAXMainWindowAttribute), standard.contains(where: { CFEqual($0, main) }) {
            return main
        }
        return standard.first { !bool($0, kAXMinimizedAttribute) } ?? standard.first
    }

    // MARK: - Displays

    /// The usable area of the screen the window in front is on, or of the main screen.
    private func currentArea() -> CGRect? {
        if let window = focusedWindow(), let frame = frame(of: window) {
            return visibleArea(for: frame)
        }
        guard let height = NSScreen.screens.first?.frame.height, let main = NSScreen.main else { return nil }
        return Geometry.flip(main.visibleFrame, primaryHeight: height)
    }

    /// The display that holds most of the window, without its menu bar and Dock, in
    /// Accessibility coordinates (origin at the top-left of the primary display).
    private func visibleArea(for window: CGRect) -> CGRect? {
        let screens = NSScreen.screens
        guard let height = screens.first?.frame.height else { return nil }
        let best = screens.max {
            Geometry.overlap(Geometry.flip($0.frame, primaryHeight: height), window)
                < Geometry.overlap(Geometry.flip($1.frame, primaryHeight: height), window)
        }
        return best.map { Geometry.flip($0.visibleFrame, primaryHeight: height) }
    }

    // MARK: - Accessibility

    /// An app that is busy redrawing (Electron apps right after a resize) can fail to answer
    /// for a moment, so the question is asked a few times before giving up.
    private func focusedWindow() -> AXUIElement? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        for attempt in 0..<5 {
            if attempt > 0 {
                usleep(40_000)
            }
            if let window = self.element(element, kAXFocusedWindowAttribute)
                ?? self.element(element, kAXMainWindowAttribute) {
                return window
            }
        }
        return nil
    }

    private func element(_ parent: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(parent, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)
    }

    private func bool(_ element: AXUIElement, _ attribute: String) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return false }
        return (value as? Bool) ?? false
    }

    private func frame(of window: AXUIElement) -> CGRect? {
        var position: CFTypeRef?
        var size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &size) == .success,
              let position, let size,
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
        else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &origin)
        AXValueGetValue(size as! AXValue, .cgSize, &extent)
        return CGRect(origin: origin, size: extent)
    }

    private func setFrame(_ rect: CGRect, of window: AXUIElement) {
        var pid: pid_t = 0
        AXUIElementGetPid(window, &pid)
        let app = AXUIElementCreateApplication(pid)

        // Chrome and Electron apps animate every Accessibility resize while this is on,
        // which leaves the window at the wrong size. Switch it off for the move.
        let enhanced = bool(app, "AXEnhancedUserInterface")
        if enhanced {
            AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse)
        }

        // Size, position, size: the first resize can be clipped by the screen the window is
        // leaving, and the move can be clipped by the size it still has.
        setSize(rect.size, of: window)
        setPosition(rect.origin, of: window)
        setSize(rect.size, of: window)

        if enhanced {
            AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
    }

    private func setPosition(_ point: CGPoint, of window: AXUIElement) {
        var point = point
        if let value = AXValueCreate(.cgPoint, &point) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
        }
    }

    private func setSize(_ size: CGSize, of window: AXUIElement) {
        var size = size
        if let value = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
        }
    }
}
