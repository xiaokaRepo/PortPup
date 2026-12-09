import AppKit
import Foundation

final class PuppyIconRenderer {
    static let shared = PuppyIconRenderer()

    private let colorfulMenuBarKey = "PortPup.colorfulMenuBarIcon"

    var isColorfulMenuBarEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: colorfulMenuBarKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: colorfulMenuBarKey)
            cachedIdleTemplate = nil
            cachedIdleColorful = nil
        }
    }

    private var cachedIdleTemplate: NSImage?
    private var cachedIdleColorful: NSImage?

    private var animationTimer: Timer?
    private var animationStartTime: CFTimeInterval = 0
    private weak var animatingButton: NSStatusBarButton?

    private init() {}

    var defaultStatusImage: NSImage {
        if isColorfulMenuBarEnabled {
            if let cached = cachedIdleColorful { return cached }
            let img = renderMenuBarFrame(doorSwing: 0, pupHopY: 0, earWiggleDeg: 0, tailWagDeg: 0, happyEyes: false, colorful: true)
            cachedIdleColorful = img
            return img
        } else {
            if let cached = cachedIdleTemplate { return cached }
            let img = renderMenuBarFrame(doorSwing: 0, pupHopY: 0, earWiggleDeg: 0, tailWagDeg: 0, happyEyes: false, colorful: false)
            cachedIdleTemplate = img
            return img
        }
    }

    /// Triggers cute damped-spring head-tilt + bounce animation (~460ms) when clicking the menu bar puppy.
    func triggerClickAnimation(on button: NSStatusBarButton?) {
        guard let button else { return }
        animationTimer?.invalidate()
        animatingButton = button
        animationStartTime = CACurrentMediaTime()
        let colorful = isColorfulMenuBarEnabled

        let duration: CFTimeInterval = 0.46
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] t in
            guard let self, let btn = self.animatingButton else {
                t.invalidate()
                return
            }
            let elapsed = CACurrentMediaTime() - self.animationStartTime
            if elapsed >= duration {
                t.invalidate()
                self.animationTimer = nil
                btn.image = self.defaultStatusImage
                return
            }

            let p = elapsed / duration
            let decay = pow(1.0 - p, 1.8)
            let pupHopY = CGFloat(-abs(sin(p * .pi * 2.0)) * decay * 1.15)
            let tiltDeltaDeg = CGFloat(sin(p * .pi * 3.0) * decay * 11.0)
            let happyEyes = p > 0.08 && p < 0.48

            btn.image = self.renderMenuBarFrame(
                doorSwing: 0,
                pupHopY: pupHopY,
                earWiggleDeg: tiltDeltaDeg,
                tailWagDeg: 0,
                happyEyes: happyEyes,
                colorful: colorful
            )
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
    }

    /// Renders the menu bar puppy icon into a crisp 22×18 status bar image.
    func renderMenuBarFrame(
        doorSwing: CGFloat,
        pupHopY: CGFloat,
        earWiggleDeg: CGFloat,
        tailWagDeg: CGFloat,
        happyEyes: Bool,
        colorful: Bool = false
    ) -> NSImage {
        let size = NSSize(width: 22, height: 18)
        let image = NSImage(size: size, flipped: true) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()

            let scale = min(rect.width, rect.height) / 21.4
            let offsetX = (rect.width - 24.0 * scale) / 2.0
            let offsetY = (rect.height - 24.0 * scale) / 2.0
            ctx.translateBy(x: offsetX, y: offsetY)
            ctx.scaleBy(x: scale, y: scale)

            self.drawPuppyHead(
                ctx: ctx,
                hopY: pupHopY,
                tiltDeltaDeg: earWiggleDeg,
                happyEyes: happyEyes,
                strokeWidth: 1.9,
                colorful: colorful
            )

            ctx.restoreGState()
            return true
        }
        image.isTemplate = !colorful
        return image
    }

    /// Renders the high-res rounded-square app emblem for AppIcon.icns, top brand pill, and README/site.
    func renderEmblemImage(size: CGSize, withBackground: Bool) -> NSImage {
        NSImage(size: size, flipped: true) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }

            if withBackground {
                let cornerRadius = rect.width * 0.225
                let bgRect = rect.insetBy(dx: rect.width * 0.04, dy: rect.height * 0.04)
                let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: cornerRadius, yRadius: cornerRadius)
                let bgGrad = NSGradient(colors: [
                    NSColor(calibratedWhite: 0.99, alpha: 1.0),
                    NSColor(calibratedRed: 0.95, green: 0.94, blue: 0.92, alpha: 1.0)
                ])
                bgGrad?.draw(in: bgPath, angle: 90)

                NSColor(calibratedWhite: 0.14, alpha: 0.10).setStroke()
                bgPath.lineWidth = max(1.0, rect.width * 0.012)
                bgPath.stroke()
            }

            ctx.saveGState()
            let scale = min(rect.width, rect.height) / 24.8
            let tx = (rect.width - 24.0 * scale) / 2.0
            let ty = (rect.height - 24.0 * scale) / 2.0
            ctx.translateBy(x: tx, y: ty)
            ctx.scaleBy(x: scale, y: scale)

            self.drawPuppyHead(
                ctx: ctx,
                hopY: 0,
                tiltDeltaDeg: 0,
                happyEyes: false,
                strokeWidth: 2.05,
                colorful: true
            )

            ctx.restoreGState()
            return true
        }
    }

    // MARK: - Core 24×24 Cute Chubby Line-Art Puppy Head

    private func drawPuppyHead(
        ctx: CGContext,
        hopY: CGFloat,
        tiltDeltaDeg: CGFloat,
        happyEyes: Bool,
        strokeWidth s: CGFloat,
        colorful: Bool
    ) {
        let inkColor = colorful
            ? NSColor(calibratedRed: 0.11, green: 0.11, blue: 0.11, alpha: 1.0)
            : NSColor.black
        let faceFill = NSColor.white

        ctx.saveGState()
        // Center around (12, 12.6) with a gentle playful -6° tilt matching the sketch
        let center = CGPoint(x: 12.0, y: 12.6 + hopY)
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: (-6.0 + tiltDeltaDeg) * .pi / 180.0)

        // 1. Continuous chubby silhouette: twin upright rounded bear-pup ears, soft U-valley, puffy cheeks, round chin
        let head = NSBezierPath()
        // Soft rounded U-dip between ears (avoids pointy cat-ear V notch)
        head.move(to: NSPoint(x: 0.0, y: -5.45))
        // Right ear
        head.curve(
            to: NSPoint(x: 3.35, y: -8.35),
            controlPoint1: NSPoint(x: 1.05, y: -5.45),
            controlPoint2: NSPoint(x: 1.65, y: -8.25)
        )
        head.curve(
            to: NSPoint(x: 6.15, y: -3.4),
            controlPoint1: NSPoint(x: 5.25, y: -8.45),
            controlPoint2: NSPoint(x: 6.35, y: -5.9)
        )
        // Temple indent -> puffy right cheek
        head.curve(
            to: NSPoint(x: 8.65, y: 1.85),
            controlPoint1: NSPoint(x: 7.75, y: -2.05),
            controlPoint2: NSPoint(x: 8.95, y: -0.1)
        )
        // Right cheek -> smooth wide round chin
        head.curve(
            to: NSPoint(x: 0.0, y: 7.45),
            controlPoint1: NSPoint(x: 8.35, y: 5.25),
            controlPoint2: NSPoint(x: 4.6, y: 7.45)
        )
        // Chin -> puffy left cheek
        head.curve(
            to: NSPoint(x: -8.65, y: 1.85),
            controlPoint1: NSPoint(x: -4.6, y: 7.45),
            controlPoint2: NSPoint(x: -8.35, y: 5.25)
        )
        // Left cheek -> temple indent
        head.curve(
            to: NSPoint(x: -6.15, y: -3.4),
            controlPoint1: NSPoint(x: -8.95, y: -0.1),
            controlPoint2: NSPoint(x: -7.75, y: -2.05)
        )
        // Left ear back to rounded U-dip
        head.curve(
            to: NSPoint(x: -3.35, y: -8.35),
            controlPoint1: NSPoint(x: -6.35, y: -5.9),
            controlPoint2: NSPoint(x: -5.25, y: -8.45)
        )
        head.curve(
            to: NSPoint(x: 0.0, y: -5.45),
            controlPoint1: NSPoint(x: -1.65, y: -8.25),
            controlPoint2: NSPoint(x: -1.05, y: -5.45)
        )
        head.close()

        if colorful {
            faceFill.setFill()
            head.fill()
        }

        inkColor.setStroke()
        head.lineWidth = s
        head.lineCapStyle = .round
        head.lineJoinStyle = .round
        head.stroke()

        // 2. Signature relaxed chill line eyes (gently sloping softly outward, or happy ^ ^ on click)
        inkColor.setStroke()
        if happyEyes {
            for sign in [-1.0, 1.0] as [CGFloat] {
                let arc = NSBezierPath()
                arc.move(to: NSPoint(x: sign * 2.25, y: -0.25))
                arc.curve(
                    to: NSPoint(x: sign * 4.65, y: -0.25),
                    controlPoint1: NSPoint(x: sign * 2.85, y: -1.45),
                    controlPoint2: NSPoint(x: sign * 4.05, y: -1.45)
                )
                arc.lineWidth = s * 0.65
                arc.lineCapStyle = .round
                arc.stroke()
            }
        } else {
            let leftEye = NSBezierPath()
            leftEye.move(to: NSPoint(x: -4.85, y: -0.15))
            leftEye.line(to: NSPoint(x: -2.35, y: -0.45))
            leftEye.lineWidth = s * 0.62
            leftEye.lineCapStyle = .round
            leftEye.stroke()

            let rightEye = NSBezierPath()
            rightEye.move(to: NSPoint(x: 2.35, y: -0.45))
            rightEye.line(to: NSPoint(x: 4.85, y: -0.15))
            rightEye.lineWidth = s * 0.62
            rightEye.lineCapStyle = .round
            rightEye.stroke()
        }

        // 3. Cute compact horizontal oval nose
        inkColor.setFill()
        let nose = NSBezierPath(ovalIn: NSRect(x: -1.08, y: 0.32, width: 2.16, height: 1.32))
        nose.fill()

        // 4. Tiny compact happy U-smile right below nose
        let smile = NSBezierPath()
        smile.move(to: NSPoint(x: -1.05, y: 2.35))
        smile.curve(
            to: NSPoint(x: 1.05, y: 2.35),
            controlPoint1: NSPoint(x: -0.55, y: 3.18),
            controlPoint2: NSPoint(x: 0.55, y: 3.18)
        )
        inkColor.setStroke()
        smile.lineWidth = s * 0.54
        smile.lineCapStyle = .round
        smile.stroke()

        ctx.restoreGState()
    }

    // MARK: - ICNS Export

    func exportICNS(to url: URL) -> Bool {
        let specs: [(type: String, px: Int)] = [
            ("icp4", 16),
            ("icp5", 32),
            ("icp6", 64),
            ("ic07", 128),
            ("ic08", 256),
            ("ic09", 512),
            ("ic10", 1024)
        ]

        var body = Data()
        for spec in specs {
            guard let png = renderPNGData(pixelSize: spec.px) else { return false }
            guard let typeData = spec.type.data(using: .ascii), typeData.count == 4 else { return false }
            var chunkLength = UInt32(8 + png.count).bigEndian
            body.append(typeData)
            body.append(Data(bytes: &chunkLength, count: 4))
            body.append(png)
        }

        var header = Data("icns".utf8)
        var totalLength = UInt32(8 + body.count).bigEndian
        header.append(Data(bytes: &totalLength, count: 4))
        header.append(body)

        do {
            try header.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private func renderPNGData(pixelSize: Int) -> Data? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelSize,
            pixelsHigh: pixelSize,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }

        rep.size = NSSize(width: pixelSize, height: pixelSize)
        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            let img = renderEmblemImage(size: NSSize(width: pixelSize, height: pixelSize), withBackground: true)
            img.draw(in: NSRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
