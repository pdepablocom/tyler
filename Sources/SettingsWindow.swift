import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

/// What the Settings window shows and changes. The saved values live in `Settings`.
final class SettingsModel: ObservableObject {
    @Published var gap: Double { didSet { Settings.shared.gap = gap } }
    @Published var expand: Double { didSet { Settings.shared.expand = expand } }
    @Published var center: Double { didSet { Settings.shared.center = center } }
    @Published private(set) var shortcuts: [String: Shortcut] = [:]
    /// The command whose shortcut is being typed.
    @Published private(set) var recording: String?
    /// Commands whose shortcut the system refused, usually because another app has it.
    @Published private(set) var unavailable: Set<String> = []
    @Published private(set) var launchAtLogin = false
    @Published private(set) var trusted = true
    @Published var loginError: String?

    /// Set by the app: release the global shortcuts while one is typed, register them again
    /// afterwards (returning the ones refused), and open the Accessibility settings.
    var pauseShortcuts: () -> Void = {}
    var applyShortcuts: () -> Set<String> = { [] }
    var grantAccess: () -> Void = {}

    private var monitor: Any?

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
    }

    func refresh(unavailable: Set<String>) {
        self.unavailable = unavailable
        launchAtLogin = SMAppService.mainApp.status == .enabled
        trusted = WindowMover.isTrusted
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

    /// A shortcut belongs to one command: giving it to another takes it from the first.
    private func assign(_ shortcut: Shortcut?, to id: String) {
        if let shortcut {
            for (other, taken) in shortcuts where other != id
                && taken.keyCode == shortcut.keyCode && taken.modifiers == shortcut.modifiers {
                Settings.shared.setShortcut(nil, for: other)
            }
        }
        Settings.shared.setShortcut(shortcut, for: id)
        load()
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
            loginError = error.localizedDescription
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
            let line: CGFloat = width > 36 ? 2 : 1.5
            let inset = line + max(2, width / 15)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: height * 0.25, style: .continuous)
                    .strokeBorder(lineWidth: line)
                ForEach(Array(regions.enumerated()), id: \.offset) { _, region in
                    RoundedRectangle(cornerRadius: height * 0.09, style: .continuous)
                        .frame(width: max(0, region.width * (width - 2 * inset)),
                               height: max(0, region.height * (height - 2 * inset)))
                        .offset(x: inset + region.minX * (width - 2 * inset),
                                y: inset + region.minY * (height - 2 * inset))
                }
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: height * 0.42, weight: .bold))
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
        Form {
            Section {
                // The menu's order, with Restore moved to the end of the list.
                ForEach(Commands.all.filter { $0.action != .restore } + Commands.all.filter { $0.action == .restore },
                        id: \.id) { command in
                    shortcutRow(command)
                }
            } header: {
                Text("Shortcuts")
            } footer: {
                Text("Click a shortcut and press the new keys. Delete clears it and Esc cancels.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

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

            HStack {
                Button("Restore Defaults") { model.restoreDefaults() }
                Spacer()
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 764)
        .alert("Tiler could not change Launch at Login", isPresented: Binding(
            get: { model.loginError != nil },
            set: { if !$0 { model.loginError = nil } }
        )) {
            Button("OK") { model.loginError = nil }
        } message: {
            Text(model.loginError ?? "")
        }
    }

    private func shortcutRow(_ command: Command) -> some View {
        let recording = model.recording == command.id
        let shortcut = model.shortcuts[command.id]
        return HStack(spacing: 12) {
            Diagram(
                regions: Settings.shared.region(for: command.action).map { [$0] } ?? [],
                symbol: command.action == .restore ? "arrow.uturn.backward" : nil
            )
            .frame(width: 30, height: 22)
            Text(command.title)
            Spacer()
            if model.unavailable.contains(command.id), !recording {
                Text("Taken by another app")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button {
                model.toggleRecording(command.id)
            } label: {
                Text(recording ? "Type shortcut" : shortcut?.label ?? "None")
                    .foregroundStyle(recording ? Color.accentColor : shortcut == nil ? Color.secondary : Color.primary)
                    .frame(minWidth: 84)
            }
            .accessibilityLabel("\(command.title) shortcut")
        }
    }

    private func sizeRow(
        _ title: String, value: Binding<Double>, range: ClosedRange<Double>, text: String, regions: [CGRect]
    ) -> some View {
        HStack(spacing: 12) {
            Diagram(regions: regions)
                .frame(width: 44, height: 32)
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

    /// The window's contents as a PNG, drawn without showing it, for `Tiler --render-ui`.
    static func snapshot(dark: Bool) -> Data? {
        let host = NSHostingView(rootView: SettingsView(model: SettingsModel()))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 764),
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
