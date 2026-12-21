import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let mover = WindowMover()
    private let hotKeys = HotKeys()
    private let picker = PickerView()
    private let panel = PanelController()
    private var statusItem: NSStatusItem!
    private var settings: SettingsWindow?
    /// Commands whose shortcut the system refused.
    private var failed: Set<String> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        registerShortcuts()
        picker.onPick = { [weak self] command in self?.pick(command) }
        // The panel has closed by now; the app in front never stopped being in front.
        panel.onPick = { [weak self] command in
            DispatchQueue.main.async { self?.mover.run(command) }
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = Icon.menuBar
        statusItem.button?.setAccessibilityLabel("Tyler")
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

    /// Opening Tyler again while it runs shows its Settings, so the app stays reachable even
    /// when its icon is hidden behind the notch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    /// Registers every command's shortcut again, after a launch or a change in Settings.
    @discardableResult
    private func registerShortcuts() -> Set<String> {
        picker.reload()
        hotKeys.removeAll()
        failed = []
        for command in Commands.all {
            guard let shortcut = Settings.shared.shortcut(for: command) else { continue }
            let registered = hotKeys.add(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) { [weak self] in
                self?.mover.run(command)
            }
            if !registered {
                failed.insert(command.id)
            }
        }
        if let shortcut = Settings.shared.panelShortcut {
            let registered = hotKeys.add(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) { [weak self] in
                self?.panel.toggle()
            }
            if !registered {
                failed.insert("panel")
            }
        }
        for workspace in Settings.shared.workspaces {
            guard let shortcut = workspace.shortcut else { continue }
            let id = workspace.id
            // Looked up again when pressed, so it applies the workspace as it is by then.
            let registered = hotKeys.add(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) { [weak self] in
                if let workspace = Settings.shared.workspaces.first(where: { $0.id == id }) {
                    self?.mover.apply(workspace)
                }
            }
            if !registered {
                failed.insert(id.uuidString)
            }
        }
        return failed
    }

    /// Without Accessibility access Tyler can do nothing, so it says where it is and how to
    /// grant it.
    private func showAccessAlert() {
        let alert = NSAlert()
        alert.messageText = "Tyler needs Accessibility access"
        alert.informativeText = "Tyler lives in the menu bar: look for the tall tile with two smaller ones beside it.\n\nTo move windows it needs your permission. Turn on Tyler in System Settings → Privacy & Security → Accessibility."
        alert.addButton(withTitle: "Open Accessibility Settings")
        alert.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            grantAccess()
        }
    }

    // MARK: - Menus

    private static let accessTag = 1
    private static let workspaceTag = 2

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

        let add = NSMenuItem(title: "Edit Positions…", action: #selector(showPositions), keyEquivalent: "")
        add.target = self
        menu.addItem(add)
        menu.addItem(.separator())

        // The workspaces go above this item, put there each time the menu opens.
        let save = NSMenuItem(title: "Save Workspace…", action: #selector(saveWorkspace), keyEquivalent: "")
        save.target = self
        menu.addItem(save)
        menu.addItem(.separator())

        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(NSMenuItem(title: "Quit Tyler", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    /// Tyler shows no menu bar of its own, but this is what makes ⌘W, ⌘, and ⌘Q work while
    /// its Settings window is in front.
    private func buildMainMenu() -> NSMenu {
        let app = NSMenu()
        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        app.addItem(settings)
        app.addItem(NSMenuItem(title: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        app.addItem(NSMenuItem(title: "Quit Tyler", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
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
        picker.reload()

        for item in menu.items where item.tag == Self.workspaceTag {
            menu.removeItem(item)
        }
        guard let save = menu.items.firstIndex(where: { $0.action == #selector(saveWorkspace) }) else { return }
        for (offset, workspace) in Settings.shared.workspaces.enumerated() {
            // A long name would widen the whole menu and spread the grid above it.
            let name = workspace.name.count > 24 ? workspace.name.prefix(23) + "…" : workspace.name
            let item = NSMenuItem(title: name, action: #selector(applyWorkspace(_:)), keyEquivalent: "")
            item.target = self
            item.tag = Self.workspaceTag
            item.representedObject = workspace.id
            if let shortcut = workspace.shortcut, !failed.contains(workspace.id.uuidString) {
                item.keyEquivalent = shortcut.menuKey
                item.keyEquivalentModifierMask = shortcut.modifierFlags
            }
            menu.insertItem(item, at: save + offset)
        }
    }

    // MARK: - Actions

    private func pick(_ command: Command) {
        statusItem.menu?.cancelTracking()
        // The menu closes first; the app that was in front keeps its focused window.
        DispatchQueue.main.async { [mover] in mover.run(command) }
    }

    @objc private func applyWorkspace(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let workspace = Settings.shared.workspaces.first(where: { $0.id == id })
        else { return }
        DispatchQueue.main.async { [mover] in mover.apply(workspace) }
    }

    /// Saves the windows on screen as a new workspace and opens Settings on it, to name it.
    @objc private func saveWorkspace() {
        let placements = mover.capture()
        guard !placements.isEmpty else {
            let alert = NSAlert()
            alert.messageText = "There are no windows to save"
            alert.informativeText = "Open and arrange the apps you want in the workspace, then try again."
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            return
        }
        Settings.shared.addWorkspace(placements)
        registerShortcuts()
        showSettings()
        settings?.model.showWorkspaces()
    }

    /// Settings on Positions, where the menu is edited.
    @objc private func showPositions() {
        showSettings()
        settings?.model.tab = .positions
    }

    @objc private func showSettings() {
        if settings == nil {
            let window = SettingsWindow()
            window.model.pauseShortcuts = { [weak self] in self?.hotKeys.removeAll() }
            window.model.applyShortcuts = { [weak self] in self?.registerShortcuts() ?? [] }
            window.model.grantAccess = { [weak self] in self?.grantAccess() }
            window.model.capture = { [weak self] in self?.mover.capture() ?? [] }
            window.model.applyWorkspace = { [weak self] workspace in self?.mover.apply(workspace) }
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

    /// A command sent by `Tyler <command>` from a terminal.
    @objc private func remoteRequest(_ note: Notification) {
        guard let name = note.object as? String else { return }
        if name == "status" {
            let frame = statusItem.button?.window?.frame ?? .zero
            let access = WindowMover.isTrusted ? "yes" : "no"
            let unavailable = failed.isEmpty ? "none" : failed.sorted().joined(separator: " ")
            Remote.answer("Accessibility access: \(access). Menu bar icon at x \(Int(frame.minX)), "
                + "\(statusItem.isVisible ? "visible" : "hidden"). Shortcuts unavailable: \(unavailable).")
        } else if name == "shortcuts" {
            Remote.answer((["panel \(Settings.shared.panelShortcut?.label ?? "none")"] + Commands.all.map { command in
                "\(command.id) \(Settings.shared.shortcut(for: command)?.label ?? "none")"
            }).joined(separator: ", "))
        } else if name == "settings" {
            showSettings()
            Remote.answer("Settings opened")
        } else if name == "panel" {
            panel.toggle()
            Remote.answer(panel.isOpen ? "Panel opened" : "Panel closed")
        } else if name == "positions" {
            showPositions()
            Remote.answer("Positions opened")
        } else if name == "workspaces" {
            let all = Settings.shared.workspaces.map { workspace in
                "\(workspace.name) [\(workspace.shortcut?.label ?? "no shortcut")]: "
                    + workspace.placements.map { "\($0.name) \($0.position ?? "as saved")" }.joined(separator: ", ")
            }
            Remote.answer(all.isEmpty ? "no workspaces" : all.joined(separator: " | "))
        } else if name == "capture" {
            let placements = mover.capture()
            Remote.answer(placements.isEmpty ? "no windows to save" : placements.map { placement in
                let region = placement.region
                return "\(placement.name) \(placement.position ?? "as saved") "
                    + String(format: "%.3f,%.3f %.3fx%.3f", region.minX, region.minY, region.width, region.height)
            }.joined(separator: " | "))
        } else if name.hasPrefix("apply ") {
            let wanted = name.dropFirst("apply ".count)
            if let workspace = Settings.shared.workspaces.first(where: { $0.name.caseInsensitiveCompare(wanted) == .orderedSame }) {
                Remote.answer(mover.apply(workspace, askForAccess: false))
            } else {
                Remote.answer("no workspace named \(wanted)")
            }
        } else if let command = Commands.find(name) {
            Remote.answer(mover.run(command, askForAccess: false))
        } else {
            Remote.answer("unknown command \(name); there are: status, shortcuts, panel, settings, positions, workspaces, capture, apply <workspace>, "
                + Commands.everything.map(\.id).joined(separator: ", "))
        }
    }
}
