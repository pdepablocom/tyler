import AppKit

/// Tiler's mark: a tall piece on the left and two pieces stacked on the right, each a little
/// different in size and a little turned, as if placed by hand. The pieces have continuous
/// corners (squircles). The menu bar icon and the app icon are drawn from the same shapes.
enum Icon {
    private struct Piece {
        let rect: CGRect
        let radius: CGFloat
        /// Degrees, counterclockwise, around the piece's own center.
        let angle: CGFloat
    }

    /// On the app icon's 1024 pt grid, centered on (512, 512).
    private static let pieces = [
        Piece(rect: CGRect(x: 288, y: 308, width: 238, height: 404), radius: 58, angle: -2),
        Piece(rect: CGRect(x: 570, y: 492, width: 166, height: 222), radius: 50, angle: 3),
        Piece(rect: CGRect(x: 566, y: 310, width: 160, height: 138), radius: 44, angle: -3.5),
    ]

    /// A rounded rectangle with Apple's continuous corner: three cubic curves per corner that
    /// ease into the straight edges, instead of a quarter circle that meets them abruptly.
    static func squircle(_ rect: CGRect, radius: CGFloat) -> CGPath {
        let reach: CGFloat = 1.52866483 // how far along each edge the corner extends, in radii
        let r = min(radius, min(rect.width, rect.height) / 2 / reach)
        let path = CGMutablePath()
        /// `a` points from the corner back along the edge we arrive on, `b` along the edge we leave on.
        func corner(_ c: CGPoint, _ a: CGVector, _ b: CGVector, first: Bool = false) {
            func p(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
                CGPoint(x: c.x + (a.dx * u + b.dx * v) * r, y: c.y + (a.dy * u + b.dy * v) * r)
            }
            if first {
                path.move(to: p(reach, 0))
            } else {
                path.addLine(to: p(reach, 0))
            }
            path.addCurve(to: p(0.63149399, 0.07491100), control1: p(1.08849296, 0), control2: p(0.86840694, 0))
            path.addCurve(to: p(0.07491100, 0.63149399), control1: p(0.37282392, 0.16905899), control2: p(0.16905899, 0.37282392))
            path.addCurve(to: p(0, reach), control1: p(0, 0.86840694), control2: p(0, 1.08849296))
        }
        corner(CGPoint(x: rect.maxX, y: rect.minY), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: 1), first: true)
        corner(CGPoint(x: rect.maxX, y: rect.maxY), CGVector(dx: 0, dy: -1), CGVector(dx: -1, dy: 0))
        corner(CGPoint(x: rect.minX, y: rect.maxY), CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: -1))
        corner(CGPoint(x: rect.minX, y: rect.minY), CGVector(dx: 0, dy: 1), CGVector(dx: 1, dy: 0))
        path.closeSubpath()
        return path
    }

    /// The three pieces on the 1024 pt grid.
    private static var mark: CGPath {
        let path = CGMutablePath()
        for piece in pieces {
            let turn = CGAffineTransform(translationX: piece.rect.midX, y: piece.rect.midY)
                .rotated(by: piece.angle * .pi / 180)
                .translatedBy(x: -piece.rect.midX, y: -piece.rect.midY)
            path.addPath(squircle(piece.rect, radius: piece.radius), transform: turn)
        }
        return path
    }

    /// A template image, so the menu bar tints it for light, dark and highlighted states.
    static var menuBar: NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            // The mark is about 450 pt wide on the grid; here it is 16 pt, centered.
            context.translateBy(x: 9, y: 8)
            context.scaleBy(x: 16.0 / 450, y: 16.0 / 450)
            context.translateBy(x: -512, y: -511)
            context.addPath(mark)
            context.setFillColor(.black)
            context.fillPath()
            return true
        }
        image.isTemplate = true
        return image
    }

    /// How the app icon's pieces are lit. Each piece is a slab of glass at its own depth.
    struct Glass {
        /// The plate's grey at the top and at the bottom: ink, lit from above.
        var plate: (top: CGFloat, bottom: CGFloat) = (0.15, 0.04)
        /// How opaque each piece is at its top and at its bottom, in the order of `pieces`:
        /// the tall one is nearly solid and the two beside it are clearer, one layer each.
        var opacity: [(top: CGFloat, bottom: CGFloat)] = [(0.94, 0.94), (0.64, 0.44), (0.42, 0.25)]
        /// How far each piece floats over the plate: scales its shadow.
        var lift: [CGFloat] = [1.3, 0.9, 0.6]
        /// The body's grey at the top and at the bottom of a piece.
        var body: (top: CGFloat, bottom: CGFloat) = (0.97, 0.80)
        /// Width of the bright edge, and how strong it is where the light arrives and leaves.
        var rim: CGFloat = 8
        var rimLight: (near: CGFloat, far: CGFloat) = (1, 0.8)
        var shadow: CGFloat = 0.6
    }

    static let glass = Glass()

    /// The app icon on Apple's 1024 pt grid: an 824 pt rounded square in ink with the mark in
    /// glass. `scale` is pixels per grid point; shadows are measured in pixels, not in points.
    static func drawAppIcon(in context: CGContext, scale: CGFloat, glass: Glass = glass) {
        let grey = CGColorSpaceCreateDeviceGray()
        func gradient(_ stops: [(CGFloat, CGFloat, CGFloat)]) -> CGGradient {
            // Each stop is (location, grey, alpha).
            CGGradient(
                colorSpace: grey, colorComponents: stops.flatMap { [$0.1, $0.2] },
                locations: stops.map(\.0), count: stops.count
            )!
        }

        // The plate.
        let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
        context.saveGState()
        context.addPath(CGPath(roundedRect: plate, cornerWidth: 185, cornerHeight: 185, transform: nil))
        context.clip()
        context.drawLinearGradient(
            gradient([(0, glass.plate.top, 1), (1, glass.plate.bottom, 1)]),
            start: CGPoint(x: 512, y: plate.maxY), end: CGPoint(x: 512, y: plate.minY), options: []
        )

        for (index, piece) in pieces.enumerated() {
            let rect = piece.rect
            let path = squircle(rect, radius: piece.radius)
            let opacity = glass.opacity[index]
            let lift = glass.lift[index]
            context.saveGState()
            context.translateBy(x: rect.midX, y: rect.midY)
            context.rotate(by: piece.angle * .pi / 180)
            context.translateBy(x: -rect.midX, y: -rect.midY)
            let around = rect.insetBy(dx: -400, dy: -400)

            // The shadow on the plate, only outside the piece so a clear piece stays clear.
            context.saveGState()
            context.addRect(around)
            context.addPath(path)
            context.clip(using: .evenOdd)
            context.setShadow(
                offset: CGSize(width: 0, height: -16 * lift * scale), blur: 40 * lift * scale,
                color: CGColor(gray: 0, alpha: glass.shadow)
            )
            context.addPath(path)
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fillPath()
            context.restoreGState()

            context.addPath(path)
            context.clip()

            // The body, brighter where the light arrives.
            context.drawLinearGradient(
                gradient([(0, glass.body.top, opacity.top), (1, glass.body.bottom, opacity.bottom)]),
                start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.minY), options: []
            )

            // Thickness: the far edge is a little darker just inside the glass.
            context.saveGState()
            context.setShadow(
                offset: CGSize(width: 0, height: 10 * scale), blur: 22 * scale,
                color: CGColor(gray: 0, alpha: 0.22)
            )
            context.addRect(around)
            context.addPath(path)
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fillPath(using: .evenOdd)
            context.restoreGState()

            // The rim: light catches the top-left edge and leaves through the bottom-right.
            context.addPath(path)
            context.setLineWidth(glass.rim * 2)
            context.replacePathWithStrokedPath()
            context.clip()
            context.drawLinearGradient(
                gradient([
                    (0, 1, glass.rimLight.near), (0.42, 1, 0.08), (0.62, 1, 0.08), (1, 1, glass.rimLight.far),
                ]),
                start: CGPoint(x: rect.minX, y: rect.maxY), end: CGPoint(x: rect.maxX, y: rect.minY), options: []
            )
            context.restoreGState()
        }
        context.restoreGState()
    }

    /// Writes the PNGs `iconutil` turns into AppIcon.icns. Used by build.sh.
    static func writeIconset(to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let pixels = points * scale
                guard let rep = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
                ), let context = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else {
                    throw CocoaError(.fileWriteUnknown)
                }
                context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
                drawAppIcon(in: context, scale: CGFloat(pixels) / 1024)
                guard let data = rep.representation(using: .png, properties: [:]) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
                try data.write(to: folder.appendingPathComponent(name))
            }
        }
    }

    /// The menu bar icon at Retina size and enlarged, to look at it outside the menu bar.
    static func writeMenuBarPreview(to file: URL) throws {
        let image = menuBar
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 18 * 12, pixelsHigh: 16 * 8,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: rep) else { throw CocoaError(.fileWriteUnknown) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor(white: 0.93, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 216, height: 128).fill()
        image.draw(in: NSRect(x: 8, y: 0, width: 144, height: 128))
        image.draw(in: NSRect(x: 168, y: 48, width: 36, height: 32))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: file)
    }
}
