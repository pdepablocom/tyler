import AppKit

/// A window that takes the keyboard without making Tyler the active app, so the app in front
/// stays in front and its window is still the one to move.
private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// The panel: the grid of positions floating in the middle of the screen, opened with one
/// shortcut. A key or a click picks a position; Esc, or a click anywhere else, closes it.
final class PanelController: NSObject, NSWindowDelegate {
    var onPick: ((Command) -> Void)?

    private let picker = PickerView(style: .panel)
    private var panel: KeyPanel?

    var isOpen: Bool { panel?.isVisible == true }

    func toggle() {
        if isOpen {
            close()
        } else {
            open()
        }
    }

    func open() {
        picker.reload()
        picker.idleTitle = NSWorkspace.shared.frontmostApplication?.localizedName ?? "No window in front"
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let size = picker.frame.size
        // The screen that has the keyboard, a little above its middle, where a dialog sits.
        let screen = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        panel.setFrame(NSRect(
            x: (screen.midX - size.width / 2).rounded(),
            y: (screen.midY - size.height / 2 + screen.height * 0.08).rounded(),
            width: size.width, height: size.height
        ), display: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(picker)
    }

    func close() {
        panel?.orderOut(nil)
    }

    private func makePanel() -> KeyPanel {
        let panel = KeyPanel(
            contentRect: NSRect(origin: .zero, size: picker.frame.size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.delegate = self

        picker.onPick = { [weak self] command in
            self?.close()
            self?.onPick?(command)
        }
        picker.onCancel = { [weak self] in self?.close() }

        // The system's own glass where it exists, and the menu's material before that.
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = 26
            glass.contentView = picker
            panel.contentView = glass
        } else {
            let effect = NSVisualEffectView()
            effect.material = .menu
            effect.state = .active
            effect.blendingMode = .behindWindow
            effect.wantsLayer = true
            effect.layer?.cornerRadius = 20
            effect.layer?.masksToBounds = true
            picker.autoresizingMask = [.width, .height]
            effect.addSubview(picker)
            panel.contentView = effect
        }
        return panel
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    /// The panel's grid as a PNG, for `Tyler --render-ui`.
    static func snapshot(hovering index: Int?, dark: Bool) -> Data? {
        let picker = PickerView(style: .panel)
        picker.idleTitle = "Safari"
        return picker.snapshot(hovering: index, dark: dark)
    }
}
