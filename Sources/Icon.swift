import AppKit
import CoreImage

/// Tyler's mark: a tall piece on the left and two pieces stacked on the right, each a little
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

    /// How the app icon is lit. Light comes from above and a little to the left. Each piece is
    /// a slab of glass at its own depth: it bends and frosts what is behind it, its edges catch
    /// the light, and it throws a shadow and a little focused light onto the plate.
    struct Glass {
        /// The plate's grey at the top and at the bottom: ink, lit from above.
        var plate: (top: CGFloat, bottom: CGFloat) = (0.2, 0.03)
        /// A pool of light on the upper part of the plate.
        var ambient: CGFloat = 0.1
        /// How much each piece frosts toward white, in the order of `pieces`. All three are
        /// white milk glass; lower values make a piece clearer, down to see-through.
        var frost: [CGFloat] = [0.97, 0.97, 0.97]
        /// How far each piece floats over the plate: scales its shadow, its caustic and how
        /// far it shifts what is behind it.
        var lift: [CGFloat] = [1.3, 0.95, 0.7]
        var shadow: CGFloat = 0.7
        /// Light the glass focuses onto the plate just below it (a caustic), per piece, and
        /// how far below.
        var caustic: [CGFloat] = [0.2, 0.1, 0.06]
        var causticDrop: CGFloat = 30
        /// How the glass bends what is behind it: below 1 it pulls the surroundings in at the
        /// edges, and `shift` moves the view as if seen a little from above, per unit of lift.
        var lens: CGFloat = 0.82
        var shift: CGPoint = CGPoint(x: -12, y: -18)
        /// How soft what is seen through the glass is, in grid points.
        var blur: CGFloat = 14
        /// The thickness of the glass: a band of light inside the edge, its width and strength.
        var edge: CGFloat = 12
        var edgeLight: CGFloat = 0.6
        /// A fine dark line inside the edge, where the glass bends the light away.
        var line: CGFloat = 0.4
        /// A soft diagonal highlight across the top-left part of each piece.
        var sheen: CGFloat = 0.25
        /// The rim: a crescent of light on the edges that face the light, `rim` points at its
        /// widest, as strong as `near` on the top left and `far` on the bottom right.
        var rim: CGFloat = 10
        var rimLight: (near: CGFloat, far: CGFloat) = (1, 0.8)
        /// A hairline all round the edge, so it stays crisp at every size.
        var hairline: CGFloat = 1.5
        var hairlineLight: CGFloat = 0.4
    }

    static let glass = Glass()

    private static let blurContext = CIContext(options: [.useSoftwareRenderer: false])

    /// `image` blurred by `radius` pixels, the same size.
    private static func blurred(_ image: CGImage, radius: CGFloat) -> CGImage {
        guard radius > 0.3 else { return image }
        let input = CIImage(cgImage: image)
        let output = input.clampedToExtent().applyingGaussianBlur(sigma: Double(radius)).cropped(to: input.extent)
        return blurContext.createCGImage(output, from: input.extent) ?? image
    }

    /// The app icon on Apple's 1024 pt grid: an 824 pt rounded square in ink with the mark in
    /// glass. `scale` is pixels per grid point; blurs, shadows and lines are measured in pixels
    /// and kept visible at the small sizes.
    static func drawAppIcon(in context: CGContext, scale: CGFloat, glass: Glass = glass) {
        let size = max(16, Int((1024 * scale).rounded()))
        let s = CGFloat(size) / 1024
        guard let layer = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }
        layer.interpolationQuality = .high
        layer.scaleBy(x: s, y: s)

        let grey = CGColorSpaceCreateDeviceGray()
        func gradient(_ stops: [(CGFloat, CGFloat, CGFloat)]) -> CGGradient {
            // Each stop is (location, grey, alpha).
            CGGradient(
                colorSpace: grey, colorComponents: stops.flatMap { [$0.1, $0.2] },
                locations: stops.map(\.0), count: stops.count
            )!
        }
        func white(_ alpha: CGFloat) -> CGColor { CGColor(gray: 1, alpha: alpha) }
        func black(_ alpha: CGFloat) -> CGColor { CGColor(gray: 0, alpha: alpha) }
        /// Pixels for a length on the grid, never thinner than `least` pixels.
        func px(_ points: CGFloat, least: CGFloat = 0) -> CGFloat { max(points * s, least) }
        let full = CGRect(x: 0, y: 0, width: 1024, height: 1024)
        /// 0 at 32 px and below, 1 from 128 px: the caustic and the bending of the glass, which
        /// would fill the gaps between the pieces at small sizes, fade out there.
        let detail = min(1, max(0, (CGFloat(size) - 32) / 96))

        // The plate: ink, lit from above, with a pool of light near the top.
        let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
        layer.addPath(CGPath(roundedRect: plate, cornerWidth: 185, cornerHeight: 185, transform: nil))
        layer.clip()
        layer.drawLinearGradient(
            gradient([(0, glass.plate.top, 1), (1, glass.plate.bottom, 1)]),
            start: CGPoint(x: 512, y: plate.maxY), end: CGPoint(x: 512, y: plate.minY), options: []
        )
        layer.drawRadialGradient(
            gradient([(0, 1, glass.ambient), (1, 1, 0)]),
            startCenter: CGPoint(x: 470, y: 900), startRadius: 0,
            endCenter: CGPoint(x: 470, y: 900), endRadius: 620, options: []
        )

        for (index, piece) in pieces.enumerated() {
            let rect = piece.rect
            let turn = CGAffineTransform(translationX: rect.midX, y: rect.midY)
                .rotated(by: piece.angle * .pi / 180)
                .translatedBy(x: -rect.midX, y: -rect.midY)
            let path = squircle(rect, radius: piece.radius).copy(using: [turn])!
            let box = path.boundingBoxOfPath
            let outside = CGMutablePath()
            outside.addRect(full.insetBy(dx: -200, dy: -200))
            outside.addPath(path)
            let lift = glass.lift[index]

            // On the plate, only outside the piece: a close contact shadow, a wide soft one,
            // and the light the glass focuses just below it.
            layer.saveGState()
            layer.addPath(outside)
            layer.clip(using: .evenOdd)
            for (offset, blur, alpha) in [(8.0, 14.0, 0.5), (30.0, 70.0, 1.0)] as [(CGFloat, CGFloat, CGFloat)] {
                layer.setShadow(
                    offset: CGSize(width: 0, height: -px(offset * lift)), blur: px(blur * lift),
                    color: black(glass.shadow * alpha)
                )
                layer.addPath(path)
                layer.setFillColor(black(1))
                layer.fillPath()
            }
            layer.setShadow(offset: .zero, blur: 0, color: nil)
            layer.restoreGState()
            if glass.caustic[index] * detail > 0 {
                layer.saveGState()
                layer.addPath(outside)
                layer.clip(using: .evenOdd)
                layer.setShadow(
                    offset: CGSize(width: px(8 * lift), height: -px(glass.causticDrop * lift)), blur: px(30 * lift),
                    color: white(glass.caustic[index] * detail)
                )
                layer.addPath(path.copy(using: [
                    CGAffineTransform(translationX: box.midX, y: box.midY).scaledBy(x: 0.92, y: 0.92)
                        .translatedBy(x: -box.midX, y: -box.midY),
                ])!)
                layer.setFillColor(white(1))
                layer.fillPath()
                layer.restoreGState()
            }

            // What the glass shows: the plate behind it, frosted, and bent so the edges pull
            // in what lies around the piece.
            guard let behind = layer.makeImage() else { continue }
            let seen = blurred(behind, radius: px(glass.blur, least: 0.5))

            layer.saveGState()
            layer.addPath(path)
            layer.clip()
            layer.saveGState()
            layer.translateBy(x: glass.shift.x * lift * detail, y: glass.shift.y * lift * detail)
            layer.translateBy(x: box.midX, y: box.midY)
            let lens = 1 - (1 - glass.lens) * detail
            layer.scaleBy(x: lens, y: lens)
            layer.translateBy(x: -box.midX, y: -box.midY)
            layer.draw(seen, in: full)
            layer.restoreGState()

            // The frost: white through the body, fuller near the top where the light enters.
            let frost = glass.frost[index]
            layer.drawLinearGradient(
                gradient([(0, 1, min(1, frost * 1.08)), (1, 0.93, frost * 0.9)]),
                start: CGPoint(x: box.midX, y: box.maxY), end: CGPoint(x: box.midX, y: box.minY), options: []
            )

            // The thickness: light bends along the inside of the edge, most on the top left,
            // a little on the bottom right where it leaves, and the far edge darkens.
            layer.saveGState()
            layer.setShadow(
                offset: CGSize(width: px(glass.edge * 0.35), height: -px(glass.edge * 0.45)),
                blur: px(glass.edge, least: 0.8), color: white(glass.edgeLight)
            )
            layer.addPath(outside)
            layer.setFillColor(white(1))
            layer.fillPath(using: .evenOdd)
            layer.setShadow(
                offset: CGSize(width: -px(glass.edge * 0.25), height: px(glass.edge * 0.3)),
                blur: px(glass.edge * 0.8, least: 0.8), color: white(glass.edgeLight * 0.45)
            )
            layer.addPath(outside)
            layer.fillPath(using: .evenOdd)
            layer.setShadow(
                offset: CGSize(width: -px(6), height: px(8)),
                blur: px(10, least: 0.6), color: black(0.28 * (1 - frost * 0.6))
            )
            layer.addPath(outside)
            layer.setFillColor(black(1))
            layer.fillPath(using: .evenOdd)
            layer.restoreGState()

            // A fine dark line just inside the edge, where the glass bends the light away: it
            // sets the rim apart from the body.
            if glass.line > 0 {
                layer.saveGState()
                layer.setShadow(offset: .zero, blur: px(5, least: 0.5), color: black(glass.line))
                layer.addPath(outside)
                layer.setFillColor(black(1))
                layer.fillPath(using: .evenOdd)
                layer.restoreGState()
            }

            // The sheen: a soft band of light across the upper part of the piece.
            layer.drawLinearGradient(
                gradient([(0, 1, glass.sheen), (0.4, 1, glass.sheen * 0.35), (0.55, 1, 0)]),
                start: CGPoint(x: box.minX, y: box.maxY), end: CGPoint(x: box.maxX, y: box.minY), options: []
            )

            // The rim. A crescent of light where the edge faces the light (top left), thicker
            // there and nothing where the edge turns away, a fainter one where the light leaves
            // (bottom right), and a hairline all round that keeps the edge crisp.
            func crescent(_ dx: CGFloat, _ dy: CGFloat, _ alpha: CGFloat, from: CGPoint, to: CGPoint) {
                guard alpha > 0 else { return }
                layer.saveGState()
                let away = CGMutablePath()
                away.addRect(full.insetBy(dx: -200, dy: -200))
                away.addPath(path, transform: CGAffineTransform(translationX: dx, y: dy))
                layer.addPath(away)
                layer.clip(using: .evenOdd)
                layer.drawLinearGradient(
                    gradient([(0, 1, alpha), (0.55, 1, alpha * 0.25), (1, 1, 0)]),
                    start: from, end: to, options: []
                )
                layer.restoreGState()
            }
            let r = max(glass.rim, 0.9 / s)
            crescent(r * 0.75, -r, glass.rimLight.near,
                     from: CGPoint(x: box.minX, y: box.maxY), to: CGPoint(x: box.maxX, y: box.minY))
            crescent(-r * 0.5, r * 0.65, glass.rimLight.far,
                     from: CGPoint(x: box.maxX, y: box.minY), to: CGPoint(x: box.minX, y: box.maxY))
            layer.addPath(path)
            layer.setLineWidth(px(glass.hairline * 2, least: 1) / s)
            layer.setStrokeColor(white(glass.hairlineLight))
            layer.strokePath()
            layer.restoreGState()
        }

        if let image = layer.makeImage() {
            context.saveGState()
            context.interpolationQuality = .high
            context.draw(image, in: full)
            context.restoreGState()
        }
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
