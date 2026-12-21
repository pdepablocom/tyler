import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

/// What the Settings window shows and changes. The saved values live in `Settings`.
final class SettingsModel: ObservableObject {
    enum Tab: Hashable {
        case positions, workspaces, general
    }

    struct Problem {
        let title: String
        let message: String
    }

    @Published var tab = Tab.positions
    /// Whether the sheet to draw a position is open. Each time it opens it starts empty.
    @Published var drawing = false {
        didSet {
            if drawing {
                draft.region = nil
                draft.name = ""
            }
        }
    }
    let draft = PositionEditor.Draft()
    @Published var cycles: Bool { didSet { Settings.shared.cycles = cycles } }
    /// The commands in the menu, and the ones waiting in the library.
    @Published private(set) var active: [Command] = []
    @Published private(set) var library: [Command] = []
    /// The position of the menu whose shortcut and place are being edited.
    @Published var selected: String?
    /// The position being dragged, in the menu or towards it.
    var dragging: String?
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
        cycles = Settings.shared.cycles
        load()
    }

    private func load() {
        shortcuts = [:]
        let everything = Commands.everything
        for command in everything {
            shortcuts[command.id] = Settings.shared.shortcut(for: command)
        }
        shortcuts["panel"] = Settings.shared.panelShortcut
        active = Commands.all
        library = everything.filter { command in !active.contains { $0.id == command.id } }
        if !active.contains(where: { $0.id == selected }) {
            selected = active.first?.id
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
        // For the arrows the first of these is an empty string, not nil.
        let plain = event.characters(byApplyingModifiers: []) ?? ""
        let key = plain.isEmpty ? event.charactersIgnoringModifiers ?? "" : plain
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

    // MARK: - Positions

    /// Puts a position from the library in the menu. If its shortcut is already in use
    /// there, it arrives without one.
    func add(_ command: Command) {
        stopRecording()
        if let shortcut = shortcuts[command.id] {
            let taken = active.contains { shortcuts[$0.id]?.matches(shortcut) == true }
                || workspaces.contains { $0.shortcut?.matches(shortcut) == true }
            if taken {
                Settings.shared.setShortcut(nil, for: command.id)
            }
        }
        Settings.shared.enabled = active.map(\.id) + [command.id]
        selected = command.id
        load()
        unavailable = applyShortcuts()
    }

    /// Moves a position of the menu one place earlier or later.
    func move(_ command: Command, by offset: Int) {
        var ids = active.map(\.id)
        guard let index = ids.firstIndex(of: command.id), ids.indices.contains(index + offset) else { return }
        ids.swapAt(index, index + offset)
        Settings.shared.enabled = ids
        load()
        unavailable = applyShortcuts()
    }

    /// Puts the dragged position where `target` is: moves it if it was in the menu already,
    /// adds it if it came from below.
    func drop(on target: String) {
        guard let dragging, dragging != target, let command = Commands.find(dragging) else { return }
        var ids = active.map(\.id)
        guard let index = ids.firstIndex(of: target) else { return }
        if let from = ids.firstIndex(of: dragging) {
            ids.remove(at: from)
            ids.insert(dragging, at: index)
            Settings.shared.enabled = ids
            selected = dragging
            load()
            unavailable = applyShortcuts()
        } else {
            add(command)
            var added = active.map(\.id)
            added.removeAll { $0 == dragging }
            added.insert(dragging, at: index)
            Settings.shared.enabled = added
            load()
            unavailable = applyShortcuts()
        }
    }

    /// The dragged position let go over the menu's area, away from any other: it joins the end.
    func dropAtEnd() {
        guard let dragging, let command = Commands.find(dragging), !active.contains(where: { $0.id == dragging }) else { return }
        add(command)
    }

    /// The dragged position let go over the ones that are not in the menu: it leaves it.
    func dropOut() {
        guard let command = active.first(where: { $0.id == dragging }) else { return }
        remove(command)
    }

    /// Takes a position out of the menu. It goes back to the library.
    func remove(_ command: Command) {
        stopRecording()
        Settings.shared.enabled = active.map(\.id).filter { $0 != command.id }
        load()
        unavailable = applyShortcuts()
    }

    /// Saves a position the user drew and puts it in the menu.
    func saveDrawing(named name: String, region: CGRect) {
        var custom = Settings.shared.customPositions
        let title = name.trimmingCharacters(in: .whitespaces)
        let position = CustomPosition(
            id: "custom-" + UUID().uuidString.lowercased(),
            title: title.isEmpty ? "Custom \(custom.count + 1)" : title, region: region
        )
        custom.append(position)
        Settings.shared.customPositions = custom
        Settings.shared.enabled = active.map(\.id) + [position.id]
        selected = position.id
        drawing = false
        load()
        unavailable = applyShortcuts()
    }

    /// Deletes a drawn position for good, wherever it is.
    func delete(_ command: Command) {
        stopRecording()
        Settings.shared.customPositions = Settings.shared.customPositions.filter { $0.id != command.id }
        Settings.shared.enabled = Settings.shared.enabled.filter { $0 != command.id }
        load()
        unavailable = applyShortcuts()
    }

    func isCustom(_ command: Command) -> Bool {
        command.id.hasPrefix("custom-")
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
            problem = Problem(title: "Tyler could not change Launch at Login", message: error.localizedDescription)
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func restoreDefaults() {
        stopRecording()
        Settings.shared.reset()
        gap = Settings.shared.gap
        expand = Settings.shared.expand
        center = Settings.shared.center
        cycles = Settings.shared.cycles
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
    /// Taller in snapshots, to see a whole tab without scrolling.
    var height: CGFloat = 640

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $model.tab) {
                Text("Positions").tag(SettingsModel.Tab.positions)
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
                case .positions: positions
                case .workspaces: workspaces
                case .general: general
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 460, height: height)
        .sheet(isPresented: $model.drawing) {
            PositionEditor(
                number: Settings.shared.customPositions.count + 1,
                save: { name, region in model.saveDrawing(named: name, region: region) },
                cancel: { model.drawing = false },
                draft: model.draft
            )
        }
        .alert(model.problem?.title ?? "", isPresented: Binding(
            get: { model.problem != nil },
            set: { if !$0 { model.problem = nil } }
        )) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem?.message ?? "")
        }
    }

    // MARK: - Positions

    private func diagram(_ command: Command) -> Diagram {
        Diagram(
            regions: Settings.shared.region(for: command.action).map { [$0] } ?? [],
            symbol: command.action == .restore ? "arrow.uturn.backward" : nil
        )
    }

    /// The menu as it is, on top, and everything that can join it, below: click or drag to
    /// add, drag to reorder, and select one to change its shortcut.
    private var positions: some View {
        Form {
            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(model.active, id: \.id) { command in
                        let selected = model.selected == command.id
                        Button {
                            model.selected = command.id
                        } label: {
                            tile(command.title, note: model.shortcuts[command.id]?.label ?? "No shortcut", lines: 1) {
                                diagram(command)
                            }
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(selected ? Color.accentColor.opacity(0.14) : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 1.5)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(command.title), in the menu")
                        .onDrag {
                            model.dragging = command.id
                            return NSItemProvider(object: command.id as NSString)
                        }
                        .onDrop(of: [UTType.plainText], delegate: PositionDrop { model.drop(on: command.id) })
                    }
                }
                .padding(.vertical, 2)
                .onDrop(of: [UTType.plainText], delegate: PositionDrop { model.dropAtEnd() })

                if let command = model.active.first(where: { $0.id == model.selected }) {
                    HStack(spacing: 8) {
                        Text(command.title)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                        Spacer()
                        recorder(command.id, shortcut: model.shortcuts[command.id], name: command.title)
                        Button {
                            model.move(command, by: -1)
                        } label: {
                            Image(systemName: "chevron.left")
                        }
                        .disabled(model.active.first?.id == command.id)
                        .help("Move it earlier in the menu")
                        .accessibilityLabel("Move \(command.title) earlier")
                        Button {
                            model.move(command, by: 1)
                        } label: {
                            Image(systemName: "chevron.right")
                        }
                        .disabled(model.active.last?.id == command.id)
                        .help("Move it later in the menu")
                        .accessibilityLabel("Move \(command.title) later")
                        Button("Remove") { model.remove(command) }
                            .help("Take it out of the menu")
                    }
                }
            } header: {
                Text("In the Menu")
            } footer: {
                footnote("Select a position to change its shortcut: click the shortcut and press the new keys (Delete clears it, Esc cancels). Drag to reorder.")
            }

            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 10) {
                    Button {
                        model.drawing = true
                    } label: {
                        tile("Draw Your Own…") {
                            ZStack {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                                Image(systemName: "plus")
                                    .font(.system(size: 12, weight: .bold))
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    ForEach(model.library, id: \.id) { command in
                        Button {
                            model.add(command)
                        } label: {
                            tile(command.title) { diagram(command) }
                        }
                        .buttonStyle(.plain)
                        .help("Add \(command.title) to the menu")
                        .accessibilityLabel("Add \(command.title) to the menu")
                        .onDrag {
                            model.dragging = command.id
                            return NSItemProvider(object: command.id as NSString)
                        }
                        .contextMenu {
                            if model.isCustom(command) {
                                Button("Delete \(command.title)", role: .destructive) { model.delete(command) }
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
                .onDrop(of: [UTType.plainText], delegate: PositionDrop { model.dropOut() })
            } header: {
                Text("Add to the Menu")
            } footer: {
                footnote("Click a position, or drag it up, to put it in the menu. Draw Your Own makes one that is not here.")
            }
        }
    }

    /// One cell: a diagram over its name, and under it a note such as its shortcut.
    private func tile<Content: View>(
        _ title: String, note: String? = nil, lines: Int = 2, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(spacing: 4) {
            content()
                .frame(width: 39, height: 30)
                .padding(.bottom, 1)
            Text(title)
                .font(.caption2)
                .foregroundStyle(note == nil ? .secondary : .primary)
                .multilineTextAlignment(.center)
                .lineLimit(lines, reservesSpace: true)
            if let note {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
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
                                ForEach(Positions.offered(with: placement.position), id: \.id) { position in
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
                HStack(spacing: 12) {
                    Text("Show the panel")
                    Spacer()
                    recorder("panel", shortcut: model.shortcuts["panel"], name: "Panel")
                }
            } footer: {
                footnote("The panel floats in the middle of the screen with every position of the menu. Press the key under one, or click it. Esc closes it.")
            }

            Section {
                Toggle("Pressing a shortcut again changes the size", isOn: $model.cycles)
            } footer: {
                footnote("The left and right arrows give a half, then a third, then two thirds. The up arrow gives Expand, then the center third, then Center.")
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
                Button("Restore the Default Menu, Shortcuts and Sizes") { model.restoreDefaults() }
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

/// What happens when a dragged position is let go over a place that takes it.
private struct PositionDrop: DropDelegate {
    let action: () -> Void

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        action()
        return true
    }
}

/// Draws a position: drag across a small screen divided in twelve columns and six rows, which
/// is enough for halves, thirds, fourths and sixths.
struct PositionEditor: View {
    private static let columns = 12
    private static let rows = 6

    /// What is being drawn. It lives outside the view because this project is built without
    /// Xcode, whose compiler plugins `@State` needs.
    final class Draft: ObservableObject {
        @Published var region: CGRect?
        @Published var name = ""
    }

    let number: Int
    let save: (String, CGRect) -> Void
    let cancel: () -> Void
    @ObservedObject var draft: Draft

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Draw a Position")
                .font(.headline)
            GeometryReader { proxy in
                let size = proxy.size
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                    Path { path in
                        for column in 1..<Self.columns {
                            let x = size.width * CGFloat(column) / CGFloat(Self.columns)
                            path.move(to: CGPoint(x: x, y: 0))
                            path.addLine(to: CGPoint(x: x, y: size.height))
                        }
                        for row in 1..<Self.rows {
                            let y = size.height * CGFloat(row) / CGFloat(Self.rows)
                            path.move(to: CGPoint(x: 0, y: y))
                            path.addLine(to: CGPoint(x: size.width, y: y))
                        }
                    }
                    .stroke(Color.primary.opacity(0.1), lineWidth: 1)
                    if let region = draft.region {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.accentColor)
                            .frame(width: region.width * size.width - 6, height: region.height * size.height - 6)
                            .offset(x: region.minX * size.width + 3, y: region.minY * size.height + 3)
                    }
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.8), lineWidth: 2)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    draft.region = Self.region(from: drag.startLocation, to: drag.location, in: size)
                })
            }
            .frame(width: 384, height: 240)
            .accessibilityLabel("Screen. Drag to draw where the window goes.")

            Text(summary)
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Name", text: $draft.name, prompt: Text("Custom \(number)"))
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { cancel() }
                    .keyboardShortcut(.cancelAction)
                Button("Add to Menu") {
                    if let region = draft.region {
                        save(draft.name, region)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(draft.region == nil)
            }
        }
        .padding(20)
        .frame(width: 424)
    }

    private var summary: String {
        guard let region = draft.region else { return "Drag across the screen to draw where the window goes." }
        let width = Int((region.width * CGFloat(Self.columns)).rounded())
        let height = Int((region.height * CGFloat(Self.rows)).rounded())
        return "\(width) of \(Self.columns) columns wide, \(height) of \(Self.rows) rows tall."
    }

    /// The cells a drag covers, from the one it started in to the one it is over.
    static func region(from start: CGPoint, to end: CGPoint, in size: CGSize) -> CGRect {
        func cell(_ value: CGFloat, _ length: CGFloat, _ count: Int) -> Int {
            min(max(Int(value / length * CGFloat(count)), 0), count - 1)
        }
        let c0 = cell(min(start.x, end.x), size.width, columns)
        let c1 = cell(max(start.x, end.x), size.width, columns)
        let r0 = cell(min(start.y, end.y), size.height, rows)
        let r1 = cell(max(start.y, end.y), size.height, rows)
        return CGRect(
            x: CGFloat(c0) / CGFloat(columns), y: CGFloat(r0) / CGFloat(rows),
            width: CGFloat(c1 - c0 + 1) / CGFloat(columns), height: CGFloat(r1 - r0 + 1) / CGFloat(rows)
        )
    }
}

/// The Settings window. It is built when opened and let go when closed, so SwiftUI costs
/// nothing while Tyler sits in the menu bar.
final class SettingsWindow: NSObject, NSWindowDelegate {
    let model = SettingsModel()
    private var window: NSWindow?

    func show(unavailable: Set<String>) {
        model.refresh(unavailable: unavailable)
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            window.title = "Tyler Settings"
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

    /// One tab of the window as a PNG, drawn without showing it, for `Tyler --render-ui`.
    static func snapshot(_ tab: SettingsModel.Tab, dark: Bool = false, height: CGFloat = 640) -> Data? {
        let model = SettingsModel()
        model.tab = tab
        if model.workspaces.isEmpty {
            model.preview([Workspace(name: "WhatsApp + Slack", placements: [
                Placement(bundleID: "net.whatsapp.WhatsApp", name: "WhatsApp", position: "first-third", region: .zero),
                Placement(bundleID: "com.tinyspeck.slackmacgap", name: "Slack", position: "last-two-thirds", region: .zero),
            ], shortcut: Shortcut(keyCode: 18, modifiers: UInt32(controlKey | optionKey), key: "1"))])
        }
        return picture(of: SettingsView(model: model, height: height), size: NSSize(width: 460, height: height), dark: dark)
    }

    /// The drawing sheet with a position already drawn.
    static func editorSnapshot() -> Data? {
        let draft = PositionEditor.Draft()
        draft.region = CGRect(x: 0, y: 0, width: 0.75, height: 1)
        let editor = PositionEditor(number: 1, save: { _, _ in }, cancel: {}, draft: draft)
        return picture(of: editor, size: NSSize(width: 424, height: 420), dark: false)
    }

    private static func picture<Content: View>(of view: Content, size: NSSize, dark: Bool) -> Data? {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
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
