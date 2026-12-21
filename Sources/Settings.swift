import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// What Settings can change, kept in the app's preferences (`defaults read com.pdepablo.tyler`).
final class Settings {
    static let shared = Settings()

    static let gapRange = 0.0...24.0
    static let expandRange = 0.7...1.0
    static let centerRange = 0.4...0.8

    private let store = UserDefaults.standard

    /// Points between neighbouring windows and around the screen.
    var gap: Double {
        get { number("gap", default: 0, in: Self.gapRange) }
        set { store.set(newValue, forKey: "gap") }
    }

    /// The share of the screen Expand takes.
    var expand: Double {
        get { number("expand", default: 0.9, in: Self.expandRange) }
        set { store.set(newValue, forKey: "expand") }
    }

    /// The share of the screen Center takes.
    var center: Double {
        get { number("center", default: 0.6, in: Self.centerRange) }
        set { store.set(newValue, forKey: "center") }
    }

    private func number(_ key: String, default value: Double, in range: ClosedRange<Double>) -> Double {
        let saved = store.object(forKey: key) as? Double ?? value
        return min(max(saved, range.lowerBound), range.upperBound)
    }

    /// The command's own shortcut unless Settings changed it; nil when it was cleared.
    func shortcut(for command: Command) -> Shortcut? {
        shortcut(id: command.id, default: command.shortcut)
    }

    /// The shortcut that opens the panel.
    var panelShortcut: Shortcut? {
        shortcut(id: "panel", default: Commands.panelShortcut)
    }

    private func shortcut(id: String, default fallback: Shortcut?) -> Shortcut? {
        guard let saved = store.dictionary(forKey: "shortcuts")?[id] as? [String: Any] else {
            return fallback
        }
        guard let code = saved["code"] as? Int, let modifiers = saved["modifiers"] as? Int,
              let key = saved["key"] as? String
        else { return nil }
        return Shortcut(keyCode: UInt32(code), modifiers: UInt32(modifiers), key: key)
    }

    /// An empty entry means "no shortcut", which is different from "the default one".
    func setShortcut(_ shortcut: Shortcut?, for id: String) {
        var all = store.dictionary(forKey: "shortcuts") ?? [:]
        if let shortcut {
            all[id] = ["code": Int(shortcut.keyCode), "modifiers": Int(shortcut.modifiers), "key": shortcut.key]
        } else {
            all[id] = [String: Any]()
        }
        store.set(all, forKey: "shortcuts")
    }

    /// Whether pressing a shortcut again moves on to the next size of its ring.
    var cycles: Bool {
        get { store.object(forKey: "cycles") as? Bool ?? true }
        set { store.set(newValue, forKey: "cycles") }
    }

    /// The ids of the commands in the menu, in its order.
    var enabled: [String] {
        get { store.stringArray(forKey: "enabled") ?? Commands.defaults }
        set { store.set(newValue, forKey: "enabled") }
    }

    /// The positions the user drew.
    var customPositions: [CustomPosition] {
        get {
            guard let data = store.data(forKey: "custom") else { return [] }
            return (try? JSONDecoder().decode([CustomPosition].self, from: data)) ?? []
        }
        set { store.set(try? JSONEncoder().encode(newValue), forKey: "custom") }
    }

    /// Restores the menu, the shortcuts and the sizes. Workspaces and drawn positions are the
    /// user's own work and stay.
    func reset() {
        for key in ["gap", "expand", "center", "shortcuts", "enabled", "cycles"] {
            store.removeObject(forKey: key)
        }
    }

    /// Where a command puts the window, as fractions of the screen. Nil for Restore.
    func region(for action: Action) -> CGRect? {
        switch action {
        case .region(let region): return region
        case .expand: return Geometry.centered(expand)
        case .center: return Geometry.centered(center)
        case .restore: return nil
        }
    }

    // MARK: - Workspaces

    var workspaces: [Workspace] {
        get {
            guard let data = store.data(forKey: "workspaces") else { return [] }
            return (try? JSONDecoder().decode([Workspace].self, from: data)) ?? []
        }
        set { store.set(try? JSONEncoder().encode(newValue), forKey: "workspaces") }
    }

    /// Where a placement puts its window: its position as Settings has it now, or the exact
    /// region it was saved with.
    func region(for placement: Placement) -> CGRect {
        if let position = Positions.all.first(where: { $0.id == placement.position }),
           let region = region(for: position.action) {
            return region
        }
        return placement.region
    }

    /// The position a saved region is, give or take two percent of the screen.
    func position(matching region: CGRect) -> Command? {
        // The ones in the menu first, so a window is recognised as a position the user knows.
        let menu = enabled
        let ordered = Positions.all.filter { menu.contains($0.id) } + Positions.all.filter { !menu.contains($0.id) }
        return ordered.first { position in
            guard let other = self.region(for: position.action) else { return false }
            return abs(other.minX - region.minX) < 0.02 && abs(other.maxX - region.maxX) < 0.02
                && abs(other.minY - region.minY) < 0.02 && abs(other.maxY - region.maxY) < 0.02
        }
    }

    /// Saves a new workspace named after its apps, with the first free ⌃⌥ number as shortcut.
    @discardableResult
    func addWorkspace(_ placements: [Placement]) -> Workspace {
        var all = workspaces
        var name = placements.prefix(2).map(\.name).joined(separator: " + ")
        if placements.count > 2 {
            name += " + \(placements.count - 2) more"
        }
        let taken = Commands.everything.compactMap { shortcut(for: $0) } + all.compactMap(\.shortcut)
            + [panelShortcut].compactMap { $0 }
        let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                      kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        let free = digits.enumerated().lazy.map { index, code in
            Shortcut(keyCode: UInt32(code), modifiers: UInt32(controlKey | optionKey), key: String(index + 1))
        }.first { candidate in !taken.contains { $0.matches(candidate) } }
        let workspace = Workspace(name: name, placements: placements, shortcut: free)
        all.append(workspace)
        workspaces = all
        return workspace
    }
}
