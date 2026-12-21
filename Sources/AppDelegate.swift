import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let mover = WindowMover()
    private let hotKeys = HotKeys()
    private let picker = PickerView()
    private var statusItem: NSStatusItem!
    private var settings: SettingsWindow?
    /// Commands whose shortcut the system refused.
    private var failed: Set<String> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        registerShortcuts()
        picker.onPick = { [weak self] command in self?.pick(command) }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = Icon.menuBar
        statusItem.button?.setAccessibilityLabel("Tiler")
        statusItem.menu = buildMenu()
        NSApp.mainMenu = buildMainMenu()

        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(remoteRequest(_:)), name: Remote.request, object: nil,
            suspensionBehavior: .deliverImmediately
        )
        // After this method returns, so the alert does not hold up the rest of the launch.
        DispatchQueue.main.async { [weak self] in
            if !WindowMover.isTrusted {
                self?.showAccessAlert()
            }
        }
    }

    /// Opening Tiler again while it runs shows its Settings, so the app stays reachable even
    /// when its icon is hidden behind the notch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    /// Registers every command's shortcut again, after a launch or a change in Settings.
    @discardableResult
    private func registerShortcuts() -> Set<String> {
        hotKeys.removeAll()
        failed = []
        for command in Commands.all {
            guard let shortcut = Settings.shared.shortcut(for: command) else { continue }
            let action = command.action
            let registered = hotKeys.add(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) { [weak self] in
                self?.mover.run(action)
            }
            if !registered {
                failed.insert(command.id)
            }
        }
        return failed
    }

    /// Without Accessibility access Tiler can do nothing, so it says where it is and how to
    /// grant it.
    private func showAccessAlert() {
        let alert = NSAlert()
        alert.messageText = "Tiler needs Accessibility access"
        alert.informativeText = "Tiler lives in the menu bar: look for the tall tile with two smaller ones beside it.\n\nTo move windows it needs your permission. Turn on Tiler in System Settings → Privacy & Security → Accessibility."
        alert.addButton(withTitle: "Open Accessibility Settings")
        alert.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            grantAccess()
        }
    }

    // MARK: - Menus

    private static let accessTag = 1

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self

        let access = NSMenuItem(title: "Grant Accessibility Access…", action: #selector(grantAccess), keyEquivalent: "")
        access.target = self
        access.tag = Self.accessTag
        menu.addItem(access)
        let accessSeparator = NSMenuItem.separator()
        accessSeparator.tag = Self.accessTag
        menu.addItem(accessSeparator)

        let grid = NSMenuItem()
        grid.view = picker
        menu.addItem(grid)
        menu.addItem(.separator())

        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(NSMenuItem(title: "Quit Tiler", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    /// Tiler shows no menu bar of its own, but this is what makes ⌘W, ⌘, and ⌘Q work while
    /// its Settings window is in front.
    private func buildMainMenu() -> NSMenu {
        let app = NSMenu()
        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        app.addItem(settings)
        app.addItem(NSMenuItem(title: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        app.addItem(NSMenuItem(title: "Quit Tiler", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        let main = NSMenu()
        let item = NSMenuItem()
        item.submenu = app
        main.addItem(item)
        return main
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let trusted = WindowMover.isTrusted
        for item in menu.items where item.tag == Self.accessTag {
            item.isHidden = trusted
        }
        picker.idleTitle = NSWorkspace.shared.frontmostApplication?.localizedName ?? "No window in front"
        picker.needsDisplay = true
    }

    // MARK: - Actions

    private func pick(_ command: Command) {
        statusItem.menu?.cancelTracking()
        // The menu closes first; the app that was in front keeps its focused window.
        DispatchQueue.main.async { [mover] in mover.run(command.action) }
    }

    @objc private func showSettings() {
        if settings == nil {
            let window = SettingsWindow()
            window.model.pauseShortcuts = { [weak self] in self?.hotKeys.removeAll() }
            window.model.applyShortcuts = { [weak self] in self?.registerShortcuts() ?? [] }
            window.model.grantAccess = { [weak self] in self?.grantAccess() }
            settings = window
        }
        settings?.show(unavailable: failed)
    }

    @objc private func grantAccess() {
        WindowMover.askForAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// A command sent by `Tiler <command>` from a terminal.
    @objc private func remoteRequest(_ note: Notification) {
        guard let name = note.object as? String else { return }
        if name == "status" {
            let frame = statusItem.button?.window?.frame ?? .zero
            let access = WindowMover.isTrusted ? "yes" : "no"
            let unavailable = failed.isEmpty ? "none" : failed.sorted().joined(separator: " ")
            Remote.answer("Accessibility access: \(access). Menu bar icon at x \(Int(frame.minX)), "
                + "\(statusItem.isVisible ? "visible" : "hidden"). Shortcuts unavailable: \(unavailable).")
        } else if name == "shortcuts" {
            Remote.answer(Commands.all.map { command in
                "\(command.id) \(Settings.shared.shortcut(for: command)?.label ?? "none")"
            }.joined(separator: ", "))
        } else if name == "settings" {
            showSettings()
            Remote.answer("Settings opened")
        } else if let command = Commands.all.first(where: { $0.id == name }) {
            Remote.answer(mover.run(command.action, askForAccess: false))
        } else {
            Remote.answer("unknown command \(name); there are: status, shortcuts, settings, "
                + Commands.all.map(\.id).joined(separator: ", "))
        }
    }
}
