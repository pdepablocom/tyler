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

    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the system dialog that sends the user to Privacy & Security > Accessibility.
    static func askForAccess() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Runs a command on the window in front. The text says what happened, for `Tiler <command>`
    /// in a terminal; shortcuts and the menu ignore it and beep when nothing can be done.
    @discardableResult
    func run(_ action: Action, askForAccess: Bool = true) -> String {
        guard Self.isTrusted else {
            if askForAccess {
                Self.askForAccess()
            }
            return "no Accessibility access"
        }
        let result = perform(action)
        if !result.moved {
            NSSound.beep()
        }
        return result.text
    }

    private func perform(_ action: Action) -> (moved: Bool, text: String) {
        guard let window = focusedWindow(), let current = frame(of: window) else {
            return (false, "no window in front")
        }
        guard !bool(window, "AXFullScreen") else {
            return (false, "the window is full screen")
        }
        let app = NSWorkspace.shared.frontmostApplication?.localizedName ?? "window"

        switch action {
        case .restore:
            guard let i = memoryIndex(of: window) else {
                return (false, "nothing to restore")
            }
            setFrame(memory[i].original, of: window)
            memory.remove(at: i)
            return (true, "\(app): \(describe(current)) -> \(describe(frame(of: window) ?? .zero))")

        case .region, .expand, .center:
            guard let region = Settings.shared.region(for: action), let area = visibleArea(for: current) else {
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
            return (true, "\(app): \(describe(current)) -> \(describe(placed)), asked for \(describe(target))")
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

    // MARK: - Displays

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
