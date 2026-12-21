import AppKit
import Carbon.HIToolbox

/// The small diagram of a layout: a screen outline with the part the window takes filled in.
enum Glyph {
    /// Its size in the menu. The proportions are those of the diagrams in macOS's own window
    /// menu: a heavy outline and a filled part that sits close to it.
    static let size = NSSize(width: 26, height: 20)

    /// `region` is a fraction of the screen from its top-left, so `rect` belongs to a flipped
    /// view. Without a region (Restore) the screen holds a return arrow. Lines and corners
    /// grow with `rect`.
    static func draw(_ region: CGRect?, in rect: CGRect, color: NSColor, context: CGContext) {
        let scale = rect.width / size.width
        let line = 2 * scale
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(line)
        context.addPath(Icon.squircle(rect.insetBy(dx: line / 2, dy: line / 2), radius: 4 * scale))
        context.strokePath()

        guard let region else {
            let style = NSImage.SymbolConfiguration(pointSize: 8.5 * scale, weight: .heavy)
                .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
            if let arrow = NSImage(systemSymbolName: "arrow.uturn.backward", accessibilityDescription: nil)?
                .withSymbolConfiguration(style) {
                let size = arrow.size
                arrow.draw(
                    in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2,
                               width: size.width, height: size.height),
                    from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil
                )
            }
            return
        }
        let inner = rect.insetBy(dx: line + 1.25 * scale, dy: line + 1.25 * scale)
        let fill = CGRect(
            x: inner.minX + region.minX * inner.width, y: inner.minY + region.minY * inner.height,
            width: region.width * inner.width, height: region.height * inner.height
        )
        context.setFillColor(color.cgColor)
        context.addPath(Icon.squircle(fill, radius: 1.5 * scale))
        context.fillPath()
    }
}

/// The grid of positions, one diagram per command, four to a row. It is drawn twice: small in
/// the status menu, and large in the panel, where every diagram also shows the key that
/// picks it. Pointing at one names it and shows its shortcut on the top line.
final class PickerView: NSView {
    struct Style {
        let glyph: NSSize
        /// The space at the sides, and between diagrams when the grid is as narrow as it can be.
        let inset: CGFloat
        let space: CGFloat
        let header: CGFloat
        let row: CGFloat
        let bottom: CGFloat
        let font: CGFloat
        /// Whether each diagram shows a key, and the keyboard picks.
        let keys: Bool

        /// The inset is the one the menu gives its item titles, so the grid lines up with them.
        static let menu = Style(glyph: Glyph.size, inset: 16, space: 16, header: 26, row: 36, bottom: 4, font: 11, keys: false)
        static let panel = Style(glyph: NSSize(width: 52, height: 40), inset: 28, space: 34, header: 44, row: 88, bottom: 16, font: 13, keys: true)
    }

    private static let columns = 4
    /// The keys of the panel, laid out on the keyboard as the diagrams are on the grid. They
    /// are key codes, so they are the same physical keys on every keyboard layout.
    private static let keys: [(code: Int, label: String)] = [
        (kVK_ANSI_1, "1"), (kVK_ANSI_2, "2"), (kVK_ANSI_3, "3"), (kVK_ANSI_4, "4"),
        (kVK_ANSI_Q, "Q"), (kVK_ANSI_W, "W"), (kVK_ANSI_E, "E"), (kVK_ANSI_R, "R"),
        (kVK_ANSI_A, "A"), (kVK_ANSI_S, "S"), (kVK_ANSI_D, "D"), (kVK_ANSI_F, "F"),
        (kVK_ANSI_Z, "Z"), (kVK_ANSI_X, "X"), (kVK_ANSI_C, "C"), (kVK_ANSI_V, "V"),
    ]

    var onPick: ((Command) -> Void)?
    var onCancel: (() -> Void)?
    /// The top line while nothing is pointed at: the app whose window will move.
    var idleTitle = "" { didSet { needsDisplay = true } }
    /// Painted behind the grid in snapshots, where there is no menu or panel underneath.
    var backdrop: NSColor?

    private let style: Style
    private var commands = Commands.all
    private var hovered: Int? {
        didSet {
            if hovered != oldValue { needsDisplay = true }
        }
    }

    init(style: Style = .menu) {
        self.style = style
        let columns = CGFloat(Self.columns)
        super.init(frame: NSRect(
            x: 0, y: 0,
            width: style.inset * 2 + columns * style.glyph.width + (columns - 1) * style.space, height: 0
        ))
        // The menu stretches the grid to its own width when an item below is wider.
        autoresizingMask = style.keys ? [] : [.width]
        setAccessibilityLabel("Positions")
        reload()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Reads the menu's commands again and grows or shrinks to the rows they need.
    func reload() {
        commands = Commands.all
        let rows = CGFloat((commands.count + Self.columns - 1) / Self.columns)
        setFrameSize(NSSize(width: frame.width, height: style.header + rows * style.row + style.bottom))
        hovered = nil
        needsDisplay = true
    }

    override var isFlipped: Bool { true }

    /// Where a command's diagram is drawn: the first and last of a row sit on the insets and
    /// the rest are spread evenly between them.
    private func glyphRect(_ index: Int) -> NSRect {
        let span = bounds.width - style.inset * 2 - style.glyph.width
        let step = span / CGFloat(Self.columns - 1)
        let top = style.header + CGFloat(index / Self.columns) * style.row
        return NSRect(
            x: style.inset + CGFloat(index % Self.columns) * step,
            y: top + (style.keys ? 10 : (style.row - style.glyph.height) / 2),
            width: style.glyph.width, height: style.glyph.height
        )
    }

    /// The highlight behind a diagram (and its key), which is also what the pointer has to be over.
    private func cellRect(_ index: Int) -> NSRect {
        let glyph = glyphRect(index)
        guard style.keys else { return glyph.insetBy(dx: -7, dy: -6) }
        return NSRect(x: glyph.minX - 14, y: glyph.minY - 10, width: glyph.width + 28, height: style.row - 6)
    }

    private func index(at point: NSPoint) -> Int? {
        commands.indices.first { cellRect($0).insetBy(dx: -1, dy: -2).contains(point) }
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        if let backdrop {
            backdrop.setFill()
            bounds.fill()
        }

        let command = hovered.map { commands[$0] }
        let font = NSFont.systemFont(ofSize: style.font, weight: .semibold)
        let title = NSAttributedString(string: command?.title ?? idleTitle, attributes: [
            .font: font,
            .foregroundColor: command == nil ? NSColor.secondaryLabelColor : NSColor.labelColor,
        ])
        let baseline = (style.header - title.size().height) / 2 + 2
        title.draw(at: NSPoint(x: style.inset, y: baseline))
        if let command, let shortcut = Settings.shared.shortcut(for: command) {
            let keys = NSAttributedString(string: shortcut.label, attributes: [
                .font: font, .foregroundColor: NSColor.secondaryLabelColor,
            ])
            keys.draw(at: NSPoint(x: bounds.maxX - style.inset - keys.size().width, y: baseline))
        }

        for (index, command) in commands.enumerated() {
            let highlighted = hovered == index
            if highlighted {
                context.setFillColor(NSColor.selectedContentBackgroundColor.cgColor)
                context.addPath(Icon.squircle(cellRect(index), radius: style.keys ? 14 : 8))
                context.fillPath()
            }
            let glyph = glyphRect(index)
            Glyph.draw(
                Settings.shared.region(for: command.action), in: glyph,
                color: highlighted ? .white : .labelColor, context: context
            )
            if style.keys, index < Self.keys.count {
                let key = NSAttributedString(string: Self.keys[index].label, attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold),
                    .foregroundColor: highlighted ? NSColor.white : NSColor.secondaryLabelColor,
                ])
                let cap = NSRect(x: glyph.midX - 11, y: glyph.maxY + 9, width: 22, height: 20)
                context.setFillColor((highlighted ? NSColor.white.withAlphaComponent(0.22) : NSColor.labelColor.withAlphaComponent(0.08)).cgColor)
                context.addPath(Icon.squircle(cap, radius: 6))
                context.fillPath()
                key.draw(at: NSPoint(x: cap.midX - key.size().width / 2, y: cap.midY - key.size().height / 2))
            }
        }
    }

    // MARK: - Pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    private func point(_ event: NSEvent) {
        hovered = index(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseEntered(with event: NSEvent) { point(event) }
    override func mouseMoved(with event: NSEvent) { point(event) }
    override func mouseDragged(with event: NSEvent) { point(event) }
    override func mouseExited(with event: NSEvent) { hovered = nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseUp(with event: NSEvent) {
        guard let index = index(at: convert(event.locationInWindow, from: nil)) else { return }
        pick(index)
    }

    private func pick(_ index: Int) {
        hovered = nil
        onPick?(commands[index])
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hovered = nil
    }

    // MARK: - Keyboard (the panel)

    override var acceptsFirstResponder: Bool { style.keys }

    /// A diagram's own key picks it. The arrows move the highlight and Return picks what is
    /// highlighted; Esc closes the panel.
    override func keyDown(with event: NSEvent) {
        let code = Int(event.keyCode)
        if let index = Self.keys.firstIndex(where: { $0.code == code }), index < commands.count {
            pick(index)
            return
        }
        let current = hovered ?? -1
        switch code {
        case kVK_Escape:
            onCancel?()
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space:
            if let hovered {
                pick(hovered)
            }
        case kVK_RightArrow:
            hovered = min(current + 1, commands.count - 1)
        case kVK_LeftArrow:
            hovered = max(current - 1, 0)
        case kVK_DownArrow:
            hovered = current < 0 ? 0 : min(current + Self.columns, commands.count - 1)
        case kVK_UpArrow:
            hovered = max(current - Self.columns, 0)
        default:
            NSSound.beep()
        }
    }

    // MARK: - Snapshot

    /// The grid as a PNG at Retina size, for `Tyler --render-ui`.
    func snapshot(hovering index: Int?, dark: Bool, width: CGFloat? = nil) -> Data? {
        if let width {
            setFrameSize(NSSize(width: width, height: frame.height))
        }
        appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        backdrop = dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.95, alpha: 1)
        hovered = index
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }
        rep.size = bounds.size
        cacheDisplay(in: bounds, to: rep)
        backdrop = nil
        hovered = nil
        return rep.representation(using: .png, properties: [:])
    }
}
