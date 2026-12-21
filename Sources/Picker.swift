import AppKit

/// The small diagram of a layout: a screen outline with the part the window takes filled in.
enum Glyph {
    /// The proportions of the diagrams in macOS's own window menu: a heavy outline and a
    /// filled part that sits close to it.
    static let size = NSSize(width: 26, height: 20)
    private static let line: CGFloat = 2
    private static let space: CGFloat = 1.25

    /// `region` is a fraction of the screen from its top-left, so `rect` belongs to a flipped
    /// view. Without a region (Restore) the screen holds a return arrow.
    static func draw(_ region: CGRect?, in rect: CGRect, color: NSColor, context: CGContext) {
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(line)
        context.addPath(Icon.squircle(rect.insetBy(dx: line / 2, dy: line / 2), radius: 4))
        context.strokePath()

        guard let region else {
            let style = NSImage.SymbolConfiguration(pointSize: 8.5, weight: .heavy)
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
        let inner = rect.insetBy(dx: line + space, dy: line + space)
        let fill = CGRect(
            x: inner.minX + region.minX * inner.width, y: inner.minY + region.minY * inner.height,
            width: region.width * inner.width, height: region.height * inner.height
        )
        context.setFillColor(color.cgColor)
        context.addPath(Icon.squircle(fill, radius: 1.5))
        context.fillPath()
    }
}

/// The grid in the status menu: one diagram per command, four to a row. Pointing at one
/// names it and shows its shortcut on the top line; clicking runs it.
final class PickerView: NSView {
    private static let columns = 4
    /// The same inset the menu gives its item titles, so the grid lines up with them on
    /// both sides however wide the menu is.
    private static let inset: CGFloat = 16
    /// The space between diagrams when the menu is as narrow as it can be.
    private static let space: CGFloat = 16
    private static let header: CGFloat = 26
    private static let row: CGFloat = 36
    private static let bottom: CGFloat = 4

    var onPick: ((Command) -> Void)?
    /// The top line while nothing is pointed at: the app whose window will move.
    var idleTitle = "" { didSet { needsDisplay = true } }
    /// Painted behind the grid in snapshots, where there is no menu underneath.
    var backdrop: NSColor?

    private var commands = Commands.all
    private var hovered: Int? {
        didSet {
            if hovered != oldValue { needsDisplay = true }
        }
    }

    init() {
        let rows = CGFloat((Commands.all.count + Self.columns - 1) / Self.columns)
        let columns = CGFloat(Self.columns)
        super.init(frame: NSRect(
            x: 0, y: 0,
            width: Self.inset * 2 + columns * Glyph.size.width + (columns - 1) * Self.space,
            height: Self.header + rows * Self.row + Self.bottom
        ))
        // The menu stretches the grid to its own width when an item below is wider.
        autoresizingMask = [.width]
        setAccessibilityLabel("Layouts")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Reads the menu's commands again and grows or shrinks to the rows they need.
    func reload() {
        commands = Commands.all
        let rows = CGFloat((commands.count + Self.columns - 1) / Self.columns)
        setFrameSize(NSSize(width: frame.width, height: Self.header + rows * Self.row + Self.bottom))
        needsDisplay = true
    }

    override var isFlipped: Bool { true }

    /// Where a command's diagram is drawn: the first and last of a row sit on the insets and
    /// the rest are spread evenly between them.
    private func glyphRect(_ index: Int) -> NSRect {
        let span = bounds.width - Self.inset * 2 - Glyph.size.width
        let step = span / CGFloat(Self.columns - 1)
        return NSRect(
            x: Self.inset + CGFloat(index % Self.columns) * step,
            y: Self.header + CGFloat(index / Self.columns) * Self.row + (Self.row - Glyph.size.height) / 2,
            width: Glyph.size.width, height: Glyph.size.height
        )
    }

    /// The highlight behind a diagram, which is also what the pointer has to be over.
    private func cellRect(_ index: Int) -> NSRect {
        glyphRect(index).insetBy(dx: -7, dy: -6)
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
        let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let title = NSAttributedString(string: command?.title ?? idleTitle, attributes: [
            .font: font,
            .foregroundColor: command == nil ? NSColor.secondaryLabelColor : NSColor.labelColor,
        ])
        let baseline = (Self.header - title.size().height) / 2 + 2
        title.draw(at: NSPoint(x: Self.inset, y: baseline))
        if let command, let shortcut = Settings.shared.shortcut(for: command) {
            let keys = NSAttributedString(string: shortcut.label, attributes: [
                .font: font, .foregroundColor: NSColor.secondaryLabelColor,
            ])
            keys.draw(at: NSPoint(x: bounds.maxX - Self.inset - keys.size().width, y: baseline))
        }

        for (index, command) in commands.enumerated() {
            let highlighted = hovered == index
            if highlighted {
                context.setFillColor(NSColor.selectedContentBackgroundColor.cgColor)
                context.addPath(Icon.squircle(cellRect(index), radius: 8))
                context.fillPath()
            }
            Glyph.draw(
                Settings.shared.region(for: command.action), in: glyphRect(index),
                color: highlighted ? .white : .labelColor, context: context
            )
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
        hovered = nil
        onPick?(commands[index])
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hovered = nil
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
