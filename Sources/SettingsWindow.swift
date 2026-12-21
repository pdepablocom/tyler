import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

/// What the Settings window shows and changes. The saved values live in `Settings`.
final class SettingsModel: ObservableObject {
    enum Tab: Hashable {
        case shortcuts, workspaces, general
    }

    struct Problem {
        let title: String
        let message: String
    }

    @Published var tab = Tab.shortcuts
    @Published var gap: Double { didSet { Settings.shared.gap = gap } }
    @Published var expand: Double { didSet { Settings.shared.expand = expand } }
    @Published var center: Double { didSet { Settings.shared.center = center } }
    @Published private(set) var shortcuts: [String: Shortcut] = [:]
    @Published private(set) var workspaces: [Workspace] = []
    /// The command or workspace whose shortcut is being typed.
    @Published private(set) var recording: String?
    /// Commands and workspaces whose shortcut the system refused, usually because another
    /// app has it.
    @Published private(set) var unavailable: Set<String> = []
    @Published private(set) var launchAtLogin = false
    @Published private(set) var trusted = true
    @Published var problem: Problem?

    /// Set by the app: release the global shortcuts while one is typed, register them again
    /// afterwards (returning the ones refused), open the Accessibility settings, read the
    /// windows on screen, and apply a workspace.
    var pauseShortcuts: () -> Void = {}
    var applyShortcuts: () -> Set<String> = { [] }
    var grantAccess: () -> Void = {}
    var capture: () -> [Placement] = { [] }
    var applyWorkspace: (Workspace) -> Void = { _ in }

    private var monitor: Any?
    private var icons: [String: NSImage] = [:]

    init() {
        gap = Settings.shared.gap
        expand = Settings.shared.expand
        center = Settings.shared.center
        load()
    }

    private func load() {
        shortcuts = [:]
        for command in Commands.all {
            shortcuts[command.id] = Settings.shared.shortcut(for: command)
        }
        workspaces = Settings.shared.workspaces
    }

    func refresh(unavailable: Set<String>) {
        self.unavailable = unavailable
        launchAtLogin = SMAppService.mainApp.status == .enabled
        trusted = WindowMover.isTrusted
        load()
    }

    func refreshAccess() {
        trusted = WindowMover.isTrusted
    }

    // MARK: - Shortcuts

    func toggleRecording(_ id: String) {
        let wasRecording = recording == id
        stopRecording()
        guard !wasRecording else { return }
        recording = id
        // Otherwise a shortcut that is already taken would move a window instead of being typed.
        pauseShortcuts()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.record(event)
            return nil
        }
    }

    func stopRecording() {
        guard recording != nil else { return }
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        recording = nil
        unavailable = applyShortcuts()
    }

    private func record(_ event: NSEvent) {
        guard let id = recording else { return }
        let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        // A global shortcut needs Control, Option or Command. Alone, Esc cancels and Delete clears.
        guard !flags.subtracting(.shift).isEmpty else {
            switch Int(event.keyCode) {
            case kVK_Escape:
                stopRecording()
            case kVK_Delete, kVK_ForwardDelete:
                assign(nil, to: id)
                stopRecording()
            default:
                NSSound.beep()
            }
            return
        }
        var modifiers = 0
        if flags.contains(.control) { modifiers |= controlKey }
        if flags.contains(.option) { modifiers |= optionKey }
        if flags.contains(.shift) { modifiers |= shiftKey }
        if flags.contains(.command) { modifiers |= cmdKey }
        let key = event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers ?? ""
        assign(Shortcut(keyCode: UInt32(event.keyCode), modifiers: UInt32(modifiers), key: key), to: id)
        stopRecording()
    }

    /// A shortcut belongs to one command or workspace: giving it to another takes it from
    /// the first.
    private func assign(_ shortcut: Shortcut?, to id: String) {
        var all = Settings.shared.workspaces
        if let shortcut {
            for (other, taken) in shortcuts where other != id && taken.matches(shortcut) {
                Settings.shared.setShortcut(nil, for: other)
            }
            for index in all.indices where all[index].id.uuidString != id
                && all[index].shortcut?.matches(shortcut) == true {
                all[index].shortcut = nil
            }
        }
        if let index = all.firstIndex(where: { $0.id.uuidString == id }) {
            all[index].shortcut = shortcut
        } else {
            Settings.shared.setShortcut(shortcut, for: id)
        }
        Settings.shared.workspaces = all
        load()
    }

    // MARK: - Workspaces

    func showWorkspaces() {
        load()
        tab = .workspaces
    }

    /// Saves the windows on screen as a new workspace.
    func newWorkspace() {
        stopRecording()
        let placements = capture()
        guard !placements.isEmpty else {
            problem = Problem(
                title: "There are no windows to save",
                message: "Open and arrange the apps you want in the workspace, then try again."
            )
            return
        }
        Settings.shared.addWorkspace(placements)
        load()
        unavailable = applyShortcuts()
    }

    private func change(_ id: UUID, _ edit: (inout Workspace) -> Void) {
        guard let index = workspaces.firstIndex(where: { $0.id == id }) else { return }
        edit(&workspaces[index])
        Settings.shared.workspaces = workspaces
    }

    func rename(_ id: UUID, to name: String) {
        change(id) { $0.name = name }
    }

    func remove(_ id: UUID) {
        stopRecording()
        workspaces.removeAll { $0.id == id }
        Settings.shared.workspaces = workspaces
        unavailable = applyShortcuts()
    }

    func remove(_ placement: UUID, from id: UUID) {
        change(id) { workspace in workspace.placements.removeAll { $0.id == placement } }
    }

    func setPosition(_ position: String?, of placement: UUID, in id: UUID) {
        change(id) { workspace in
            if let index = workspace.placements.firstIndex(where: { $0.id == placement }) {
                workspace.placements[index].position = position
            }
        }
    }

    func add(_ app: NSRunningApplication, to id: UUID) {
        guard let bundleID = app.bundleIdentifier else { return }
        change(id) { workspace in
            workspace.placements.append(Placement(
                bundleID: bundleID, name: app.localizedName ?? bundleID,
                position: "center", region: Geometry.centered(Settings.shared.center)
            ))
        }
    }

    /// The apps that are open and not yet in the workspace.
    func appsToAdd(to workspace: Workspace) -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { app in
                app.activationPolicy == .regular && app.bundleIdentifier != nil
                    && app.bundleIdentifier != Bundle.main.bundleIdentifier
                    && !workspace.placements.contains { $0.bundleID == app.bundleIdentifier }
            }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    func icon(for bundleID: String) -> NSImage {
        if let icon = icons[bundleID] {
            return icon
        }
        let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            .map { NSWorkspace.shared.icon(forFile: $0.path) }
            ?? NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
        icons[bundleID] = icon
        return icon
    }

    /// Shows workspaces without saving them, for the snapshot of the window.
    func preview(_ workspaces: [Workspace]) {
        self.workspaces = workspaces
    }

    // MARK: - Everything else

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            problem = Problem(title: "Tiler could not change Launch at Login", message: error.localizedDescription)
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func restoreDefaults() {
        stopRecording()
        Settings.shared.reset()
        gap = Settings.shared.gap
        expand = Settings.shared.expand
        center = Settings.shared.center
        load()
        unavailable = applyShortcuts()
    }
}

/// The same diagram the menu draws, in SwiftUI: a screen with one or more parts filled in.
private struct Diagram: View {
    var regions: [CGRect] = []
    var symbol: String?

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            // The menu's proportions: a 2 pt outline on a diagram 26 pt wide.
            let line = width / 13
            let inset = line + width / 21
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: height * 0.2, style: .continuous)
                    .strokeBorder(lineWidth: line)
                // Several windows are drawn a hair apart, so neighbours do not merge into one.
                let apart: CGFloat = regions.count > 1 ? width / 50 : 0
                ForEach(Array(regions.enumerated()), id: \.offset) { _, region in
                    RoundedRectangle(cornerRadius: height * 0.075, style: .continuous)
                        .frame(width: max(0, region.width * (width - 2 * inset) - 2 * apart),
                               height: max(0, region.height * (height - 2 * inset) - 2 * apart))
                        .offset(x: inset + region.minX * (width - 2 * inset) + apart,
                                y: inset + region.minY * (height - 2 * inset) + apart)
                }
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: height * 0.43, weight: .heavy))
                        .frame(width: width, height: height)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $model.tab) {
                Text("Shortcuts").tag(SettingsModel.Tab.shortcuts)
                Text("Workspaces").tag(SettingsModel.Tab.workspaces)
                Text("General").tag(SettingsModel.Tab.general)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 2)

            Group {
                switch model.tab {
                case .shortcuts: shortcuts
                case .workspaces: workspaces
                case .general: general
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 460, height: 524)
        .alert(model.problem?.title ?? "", isPresented: Binding(
            get: { model.problem != nil },
            set: { if !$0 { model.problem = nil } }
        )) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem?.message ?? "")
        }
    }

    // MARK: - Shortcuts

    private var shortcuts: some View {
        Form {
            Section {
                // The menu's order, with Restore moved to the end of the list.
                ForEach(Commands.all.filter { $0.action != .restore } + Commands.all.filter { $0.action == .restore },
                        id: \.id) { command in
                    HStack(spacing: 12) {
                        Diagram(
                            regions: Settings.shared.region(for: command.action).map { [$0] } ?? [],
                            symbol: command.action == .restore ? "arrow.uturn.backward" : nil
                        )
                        .frame(width: 26, height: 20)
                        Text(command.title)
                        Spacer()
                        recorder(command.id, shortcut: model.shortcuts[command.id], name: command.title)
                    }
                }
            } footer: {
                footnote("Click a shortcut and press the new keys. Delete clears it and Esc cancels.")
            }
        }
    }

    /// The button that shows a shortcut and records a new one.
    @ViewBuilder
    private func recorder(_ id: String, shortcut: Shortcut?, name: String) -> some View {
        let recording = model.recording == id
        if model.unavailable.contains(id), !recording {
            Text("Taken by another app")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        Button {
            model.toggleRecording(id)
        } label: {
            Text(recording ? "Type shortcut" : shortcut?.label ?? "None")
                .foregroundStyle(recording ? Color.accentColor : shortcut == nil ? Color.secondary : Color.primary)
                .frame(minWidth: 84)
        }
        .accessibilityLabel("\(name) shortcut")
    }

    private func footnote(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Workspaces

    private var workspaces: some View {
        Form {
            ForEach(model.workspaces) { workspace in
                Section {
                    HStack(spacing: 12) {
                        Diagram(regions: workspace.placements.map { Settings.shared.region(for: $0) })
                            .frame(width: 39, height: 30)
                        TextField("Name", text: Binding(
                            get: { workspace.name },
                            set: { model.rename(workspace.id, to: $0) }
                        ))
                        .textFieldStyle(.plain)
                        .fontWeight(.semibold)
                        .labelsHidden()
                        recorder(workspace.id.uuidString, shortcut: workspace.shortcut, name: workspace.name)
                    }
                    ForEach(workspace.placements) { placement in
                        HStack(spacing: 10) {
                            Image(nsImage: model.icon(for: placement.bundleID))
                                .resizable()
                                .frame(width: 22, height: 22)
                                .accessibilityHidden(true)
                            Text(placement.name)
                                .lineLimit(1)
                            Spacer()
                            Picker("Position of \(placement.name)", selection: Binding(
                                get: { placement.position },
                                set: { model.setPosition($0, of: placement.id, in: workspace.id) }
                            )) {
                                ForEach(Positions.all, id: \.id) { position in
                                    Text(position.title).tag(String?.some(position.id))
                                }
                                Divider()
                                Text("As Saved").tag(String?.none)
                            }
                            .labelsHidden()
                            .frame(width: 160)
                            Button {
                                model.remove(placement.id, from: workspace.id)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.borderless)
                            .help("Remove \(placement.name) from this workspace")
                            .accessibilityLabel("Remove \(placement.name)")
                        }
                    }
                    HStack {
                        Menu("Add App") {
                            ForEach(model.appsToAdd(to: workspace), id: \.processIdentifier) { app in
                                Button(app.localizedName ?? "") { model.add(app, to: workspace.id) }
                            }
                        }
                        .fixedSize()
                        Spacer()
                        Button("Delete", role: .destructive) { model.remove(workspace.id) }
                        Button("Apply") { model.applyWorkspace(workspace) }
                    }
                }
            }
            Section {
                Button("Save Current Windows as a Workspace") { model.newWorkspace() }
            } footer: {
                footnote("Arrange your windows the way you like them and save them here. The workspace's shortcut puts every app back in its place on the screen you are using, and opens the ones that are closed.")
            }
        }
    }

    // MARK: - General

    private var general: some View {
        Form {
            Section("Sizes") {
                sizeRow(
                    "Gap", value: gapBinding, range: Settings.gapRange,
                    text: model.gap == 0 ? "None" : "\(Int(model.gap)) pt",
                    regions: gapRegions
                )
                sizeRow(
                    "Expand", value: percent(\.expand), range: Settings.expandRange,
                    text: "\(Int((model.expand * 100).rounded())) %",
                    regions: [Geometry.centered(model.expand)]
                )
                sizeRow(
                    "Center", value: percent(\.center), range: Settings.centerRange,
                    text: "\(Int((model.center * 100).rounded())) %",
                    regions: [Geometry.centered(model.center)]
                )
            }

            Section {
                Toggle("Launch at login", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                if !model.trusted {
                    LabeledContent("Accessibility access is off") {
                        Button("Open Settings…") { model.grantAccess() }
                    }
                }
            }

            Section {
                Button("Restore Default Shortcuts and Sizes") { model.restoreDefaults() }
            }
        }
    }

    private func sizeRow(
        _ title: String, value: Binding<Double>, range: ClosedRange<Double>, text: String, regions: [CGRect]
    ) -> some View {
        HStack(spacing: 12) {
            Diagram(regions: regions)
                .frame(width: 39, height: 30)
            Text(title)
                .frame(width: 54, alignment: .leading)
            Slider(value: value, in: range)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .accessibilityLabel(title)
            Text(text)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 46, alignment: .trailing)
        }
    }

    /// Whole even points.
    private var gapBinding: Binding<Double> {
        Binding(get: { model.gap }, set: { model.gap = ($0 / 2).rounded() * 2 })
    }

    /// Steps of five percent.
    private func percent(_ path: ReferenceWritableKeyPath<SettingsModel, Double>) -> Binding<Double> {
        Binding(get: { model[keyPath: path] }, set: { model[keyPath: path] = ($0 * 20).rounded() / 20 })
    }

    /// Two halves with the gap drawn four times its real size, so it shows at this scale.
    private var gapRegions: [CGRect] {
        let gap = model.gap / 24 * 0.14
        return [
            CGRect(x: gap, y: gap * 1.4, width: 0.5 - gap * 1.5, height: 1 - gap * 2.8),
            CGRect(x: 0.5 + gap * 0.5, y: gap * 1.4, width: 0.5 - gap * 1.5, height: 1 - gap * 2.8),
        ]
    }
}

/// The Settings window. It is built when opened and let go when closed, so SwiftUI costs
/// nothing while Tiler sits in the menu bar.
final class SettingsWindow: NSObject, NSWindowDelegate {
    let model = SettingsModel()
    private var window: NSWindow?

    func show(unavailable: Set<String>) {
        model.refresh(unavailable: unavailable)
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            window.title = "Tiler Settings"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        model.refreshAccess()
    }

    func windowDidResignKey(_ notification: Notification) {
        model.stopRecording()
    }

    func windowWillClose(_ notification: Notification) {
        model.stopRecording()
        DispatchQueue.main.async { [weak self] in self?.window = nil }
    }

    /// One tab of the window as a PNG, drawn without showing it, for `Tiler --render-ui`.
    static func snapshot(_ tab: SettingsModel.Tab, dark: Bool = false) -> Data? {
        let model = SettingsModel()
        model.tab = tab
        if model.workspaces.isEmpty {
            model.preview([Workspace(name: "WhatsApp + Slack", placements: [
                Placement(bundleID: "net.whatsapp.WhatsApp", name: "WhatsApp", position: "first-third", region: .zero),
                Placement(bundleID: "com.tinyspeck.slackmacgap", name: "Slack", position: "last-two-thirds", region: .zero),
            ], shortcut: Shortcut(keyCode: 18, modifiers: UInt32(controlKey | optionKey), key: "1"))])
        }
        let host = NSHostingView(rootView: SettingsView(model: model))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 524),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }
}
