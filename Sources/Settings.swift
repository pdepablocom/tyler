import CoreGraphics
import Foundation

/// What Settings can change, kept in the app's preferences (`defaults read com.pdepablo.tiler`).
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
        guard let saved = store.dictionary(forKey: "shortcuts")?[command.id] as? [String: Any] else {
            return command.shortcut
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

    func reset() {
        for key in ["gap", "expand", "center", "shortcuts"] {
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
}
