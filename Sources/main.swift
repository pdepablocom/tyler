import AppKit

let arguments = CommandLine.arguments.dropFirst()

if arguments.contains("--selftest") {
    exit(SelfTest.run() ? 0 : 1)
}

// `--make-icon <folder.iconset> [menu-bar-preview.png]`, used by build.sh.
if let flag = arguments.firstIndex(of: "--make-icon") {
    let paths = Array(arguments[(flag + 1)...])
    guard let iconset = paths.first else {
        print("usage: Tyler --make-icon <folder.iconset> [menu-bar-preview.png]")
        exit(1)
    }
    do {
        try Icon.writeIconset(to: URL(fileURLWithPath: iconset))
        if paths.count > 1 {
            try Icon.writeMenuBarPreview(to: URL(fileURLWithPath: paths[1]))
        }
        exit(0)
    } catch {
        print("could not write the icon: \(error.localizedDescription)")
        exit(1)
    }
}

// `--render-ui <folder>` draws the menu's grid and the Settings window into PNGs without
// showing either, to look at them after a change.
if let flag = arguments.firstIndex(of: "--render-ui"), let folder = arguments[(flag + 1)...].first {
    _ = NSApplication.shared
    let url = URL(fileURLWithPath: folder)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    let picker = PickerView()
    picker.idleTitle = "Safari"
    let images: [(String, Data?)] = [
        ("menu-light.png", picker.snapshot(hovering: nil, dark: false)),
        ("menu-light-hover.png", picker.snapshot(hovering: 2, dark: false)),
        ("menu-dark-hover.png", picker.snapshot(hovering: 6, dark: true)),
        ("menu-wide.png", picker.snapshot(hovering: 4, dark: false, width: 230)),
        ("panel-light.png", PanelController.snapshot(hovering: 5, dark: false)),
        ("panel-dark.png", PanelController.snapshot(hovering: nil, dark: true)),
        ("settings-positions.png", SettingsWindow.snapshot(.positions)),
        ("settings-positions-all.png", SettingsWindow.snapshot(.positions, height: 900)),
        ("settings-editor.png", SettingsWindow.editorSnapshot()),
        ("settings-workspaces.png", SettingsWindow.snapshot(.workspaces)),
        ("settings-general.png", SettingsWindow.snapshot(.general)),
        ("settings-workspaces-dark.png", SettingsWindow.snapshot(.workspaces, dark: true)),
    ]
    for (name, data) in images {
        guard let data, (try? data.write(to: url.appendingPathComponent(name))) != nil else {
            print("could not draw \(name)")
            exit(1)
        }
    }
    exit(0)
}

// `Tyler first-third`, `Tyler status`: handed to the app that is already running.
if let command = arguments.first, !command.hasPrefix("-") {
    exit(Remote.send(arguments.joined(separator: " ")) ? 0 : 1)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
