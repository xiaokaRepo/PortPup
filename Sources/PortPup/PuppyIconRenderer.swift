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
            let img = renderMenuBarFrame(headTiltDeg: 0, earWiggleDeg: 0, boneChewDeg: 0, boneChewY: 0, happyEyes: false, colorful: true)
            cachedIdleColorful = img
            return img
        } else {
            if let cached = cachedIdleTemplate { return cached }
            let img = renderMenuBarFrame(headTiltDeg: 0, earWiggleDeg: 0, boneChewDeg: 0, boneChewY: 0, happyEyes: false, colorful: false)
            cachedIdleTemplate = img
            return img
        }
    }

    /// Triggers Kubai Line damped-spring chewing & ear-wiggle motion on click (~460ms, stays strictly inside 0..24).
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
            // Kubai damped spring envelope: snappy start, smooth settle to 0 velocity
            let decay = pow(1.0 - p, 1.8)
            let headDeg = CGFloat(sin(p * .pi * 2.0) * decay * 5.0)
            let earDeg = CGFloat(sin(p * .pi * 3.0) * decay * 11.5)
            let boneDeg = CGFloat(sin(p * .pi * 4.0) * decay * 8.0)
            let boneY = CGFloat(-abs(sin(p * .pi * 3.0)) * decay * 0.65)
            let happyEyes = p > 0.08 && p < 0.46

            btn.image = self.renderMenuBarFrame(
                headTiltDeg: headDeg,
                earWiggleDeg: earDeg,
                boneChewDeg: boneDeg,
                boneChewY: boneY,
                happyEyes: happyEyes,
                colorful: colorful
            )
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
    }

    /// Renders our Kubai-Line-spec (24×24 grid, round caps/joins) 线条小狗啃骨头 for macOS menu bar.
    func renderMenuBarFrame(
        headTiltDeg: CGFloat,
        earWiggleDeg: CGFloat,
        boneChewDeg: CGFloat,
        boneChewY: CGFloat,
        happyEyes: Bool,
        colorful: Bool = false
    ) -> NSImage {
        let size = NSSize(width: 22, height: 18)
        let image = NSImage(size: size, flipped: true) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()

            let scale = min(rect.width, rect.height) / 23.0
            let offsetX = (rect.width - 24.0 * scale) / 2.0
            let offsetY = (rect.height - 24.0 * scale) / 2.0
            ctx.translateBy(x: offsetX, y: offsetY)
            ctx.scaleBy(x: scale, y: scale)

            self.drawMalteseBoneIcon(
                ctx: ctx,
                headTiltDeg: headTiltDeg,
                earWiggleDeg: earWiggleDeg,
                boneChewDeg: boneChewDeg,
                boneChewY: boneChewY,
                happyEyes: happyEyes,
                strokeWidth: 1.65,
                colorful: colorful
            )

            ctx.restoreGState()
            return true
        }
        image.isTemplate = !colorful
        return image
    }

    /// Renders the matching 线条小狗啃骨头 emblem (white fluffy Maltese + rosy cheeks + cream bone) for Popover & AppIcon.
    func renderEmblemImage(size: CGSize, withBackground: Bool) -> NSImage {
        NSImage(size: size, flipped: true) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }

            if withBackground {
                let cornerRadius = rect.width * 0.225
                let bgPath = NSBezierPath(
                    roundedRect: rect.insetBy(dx: rect.width * 0.04, dy: rect.height * 0.04),
                    xRadius: cornerRadius,
                    yRadius: cornerRadius
                )
                let bgGrad = NSGradient(colors: [
                    NSColor(calibratedRed: 0.99, green: 0.955, blue: 0.91, alpha: 1.0),
                    NSColor(calibratedRed: 0.96, green: 0.895, blue: 0.83, alpha: 1.0)
                ])
                bgGrad?.draw(in: bgPath, angle: 90)

                NSColor(calibratedRed: 0.88, green: 0.79, blue: 0.70, alpha: 0.55).setStroke()
                bgPath.lineWidth = rect.width * 0.012
                bgPath.stroke()
            }

            ctx.saveGState()
            let scale = min(rect.width, rect.height) / 27.5
            let tx = (rect.width - 24.0 * scale) / 2.0
            let ty = (rect.height - 24.0 * scale) / 2.0
            ctx.translateBy(x: tx, y: ty)
            ctx.scaleBy(x: scale, y: scale)

            self.drawMalteseBoneIcon(
                ctx: ctx,
                headTiltDeg: 0,
                earWiggleDeg: 0,
                boneChewDeg: 0,
                boneChewY: 0,
                happyEyes: false,
                strokeWidth: 1.65,
                colorful: true
            )

            ctx.restoreGState()
            return true
        }
    }

    /// Core Kubai-Line 24×24 drawing routine for 线条小狗啃骨头 (Maltese puppy chewing a bone).
    private func drawMalteseBoneIcon(
        ctx: CGContext,
        headTiltDeg: CGFloat,
        earWiggleDeg: CGFloat,
        boneChewDeg: CGFloat,
        boneChewY: CGFloat,
        happyEyes: Bool,
        strokeWidth s: CGFloat,
        colorful: Bool
    ) {
        let inkColor = colorful
            ? NSColor(calibratedRed: 0.17, green: 0.15, blue: 0.14, alpha: 1.0)
            : NSColor.black
        let furFill = NSColor(calibratedRed: 1.0, green: 0.996, blue: 0.99, alpha: 1.0)
        let earFill = NSColor(calibratedRed: 0.995, green: 0.975, blue: 0.955, alpha: 1.0)
        let boneFill = NSColor(calibratedRed: 1.0, green: 0.92, blue: 0.74, alpha: 1.0)
        let blushColor = NSColor(calibratedRed: 1.0, green: 0.54, blue: 0.62, alpha: 0.55)

        ctx.saveGState()
        ctx.translateBy(x: 12.0, y: 12.5)
        ctx.rotate(by: headTiltDeg * .pi / 180.0)
        ctx.translateBy(x: -12.0, y: -12.5)

        let headPath = makeFluffyHeadPath()
        let leftEarPath = makeFluffyEarPath(isLeft: true)
        let rightEarPath = makeFluffyEarPath(isLeft: false)

        // 1. Fluffy Maltese Cloud Ears (drawn right behind/alongside head in Kubai outer-stroke order)
        drawFluffyEar(
            ctx: ctx,
            path: leftEarPath,
            pivot: CGPoint(x: 5.5, y: 6.2),
            angleDeg: earWiggleDeg,
            strokeWidth: s,
            inkColor: inkColor,
            fillColor: colorful ? earFill : nil
        )
        drawFluffyEar(
            ctx: ctx,
            path: rightEarPath,
            pivot: CGPoint(x: 18.5, y: 6.2),
            angleDeg: -earWiggleDeg,
            strokeWidth: s,
            inkColor: inkColor,
            fillColor: colorful ? earFill : nil
        )

        // 2. Fluffy Maltese Head (Primary)
        if colorful {
            // Kubai outside-outline technique: stroke at 2*s first, then fill on top so interior stays spacious!
            inkColor.setStroke()
            headPath.lineWidth = s * 1.9
            headPath.lineCapStyle = .round
            headPath.lineJoinStyle = .round
            headPath.stroke()

            furFill.setFill()
            headPath.fill()
        } else {
            ctx.saveGState()
            ctx.setBlendMode(.clear)
            headPath.fill()
            ctx.restoreGState()

            inkColor.setStroke()
            headPath.lineWidth = s
            headPath.lineCapStyle = .round
            headPath.lineJoinStyle = .round
            headPath.stroke()
        }

        // 3. Cute Rosy Cheeks (colorful mode only)
        if colorful {
            blushColor.setFill()
            NSBezierPath(ovalIn: NSRect(x: 6.3, y: 10.9, width: 2.1, height: 1.35)).fill()
            NSBezierPath(ovalIn: NSRect(x: 15.6, y: 10.9, width: 2.1, height: 1.35)).fill()
        }

        // 4. Signature 线条小狗 Wide-Set Cute Dot Eyes (Detail)
        if happyEyes {
            inkColor.setStroke()
            for cx in [8.8, 15.2] as [CGFloat] {
                let arc = NSBezierPath()
                arc.move(to: NSPoint(x: cx - 1.15, y: 10.2))
                arc.curve(
                    to: NSPoint(x: cx + 1.15, y: 10.2),
                    controlPoint1: NSPoint(x: cx - 0.55, y: 8.7),
                    controlPoint2: NSPoint(x: cx + 0.55, y: 8.7)
                )
                arc.lineWidth = s * 0.85
                arc.lineCapStyle = .round
                arc.stroke()
            }
        } else {
            inkColor.setFill()
            let eyeR: CGFloat = 0.92
            NSBezierPath(ovalIn: NSRect(x: 8.8 - eyeR, y: 9.7 - eyeR, width: eyeR * 2, height: eyeR * 2)).fill()
            NSBezierPath(ovalIn: NSRect(x: 15.2 - eyeR, y: 9.7 - eyeR, width: eyeR * 2, height: eyeR * 2)).fill()
        }

        // 5. Tiny Cute Nose + Delicate 'w' Upper Lip
        inkColor.setFill()
        NSBezierPath(ovalIn: NSRect(x: 12.0 - 1.05, y: 10.8 - 0.75, width: 2.1, height: 1.5)).fill()

        let mouth = NSBezierPath()
        mouth.move(to: NSPoint(x: 10.2, y: 12.7))
        mouth.curve(to: NSPoint(x: 12.0, y: 12.5), controlPoint1: NSPoint(x: 10.75, y: 13.45), controlPoint2: NSPoint(x: 11.5, y: 13.35))
        mouth.curve(to: NSPoint(x: 13.8, y: 12.7), controlPoint1: NSPoint(x: 12.5, y: 13.35), controlPoint2: NSPoint(x: 13.25, y: 13.45))
        inkColor.setStroke()
        mouth.lineWidth = s * 0.72
        mouth.lineCapStyle = .round
        mouth.lineJoinStyle = .round
        mouth.stroke()

        // 6. Plump Cartoon Dog Bone Chomped in Its Mouth! (Kubai occ cutout + roomy interior + playful chew wiggle)
        ctx.saveGState()
        let boneCenter = CGPoint(x: 12.0, y: 17.6 + boneChewY)
        ctx.translateBy(x: boneCenter.x, y: boneCenter.y)
        ctx.rotate(by: (-5.5 + boneChewDeg) * .pi / 180.0)

        let bonePath = makeKubaiLineBonePath(halfShaft: 3.35, shaftHalfH: 1.48, knobR: 1.85)

        if colorful {
            // Kubai outside-outline trick: crisp dark outline outside, plump cream bone inside!
            inkColor.setStroke()
            bonePath.lineWidth = s * 1.85
            bonePath.lineCapStyle = .round
            bonePath.lineJoinStyle = .round
            bonePath.stroke()

            boneFill.setFill()
            bonePath.fill()
        } else {
            // Kubai `occ` cutout clears the chin line cleanly behind the bone
            ctx.saveGState()
            ctx.setBlendMode(.clear)
            bonePath.fill()
            bonePath.lineWidth = s + 1.0
            bonePath.lineJoinStyle = .round
            bonePath.stroke()
            ctx.restoreGState()

            inkColor.setStroke()
            bonePath.lineWidth = s * 0.92
            bonePath.lineCapStyle = .round
            bonePath.lineJoinStyle = .round
            bonePath.stroke()
        }
        ctx.restoreGState()

        ctx.restoreGState()
    }

    private func drawFluffyEar(
        ctx: CGContext,
        path: NSBezierPath,
        pivot: CGPoint,
        angleDeg: CGFloat,
        strokeWidth s: CGFloat,
        inkColor: NSColor,
        fillColor: NSColor?
    ) {
        ctx.saveGState()
        ctx.translateBy(x: pivot.x, y: pivot.y)
        ctx.rotate(by: angleDeg * .pi / 180.0)
        ctx.translateBy(x: -pivot.x, y: -pivot.y)

        if let fillColor {
            inkColor.setStroke()
            path.lineWidth = s * 1.9
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()

            fillColor.setFill()
            path.fill()
        } else {
            inkColor.setStroke()
            path.lineWidth = s
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
        }
        ctx.restoreGState()
    }

    // MARK: - Kubai 24×24 Geometry Paths

    /// Soft, chubby Maltese puppy head (outer x: 4.5..19.5, y: 2.8..17.0).
    private func makeFluffyHeadPath() -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: 12.0, y: 3.6))
        // Right crown -> wide fluffy Maltese cheek
        p.curve(
            to: NSPoint(x: 18.7, y: 10.8),
            controlPoint1: NSPoint(x: 16.5, y: 3.6),
            controlPoint2: NSPoint(x: 18.9, y: 6.4)
        )
        // Right cheek -> chin
        p.curve(
            to: NSPoint(x: 12.0, y: 16.4),
            controlPoint1: NSPoint(x: 18.6, y: 14.5),
            controlPoint2: NSPoint(x: 15.8, y: 16.4)
        )
        // Chin -> left fluffy cheek
        p.curve(
            to: NSPoint(x: 5.3, y: 10.8),
            controlPoint1: NSPoint(x: 8.2, y: 16.4),
            controlPoint2: NSPoint(x: 5.4, y: 14.5)
        )
        // Left cheek -> crown
        p.curve(
            to: NSPoint(x: 12.0, y: 3.6),
            controlPoint1: NSPoint(x: 5.1, y: 6.4),
            controlPoint2: NSPoint(x: 7.5, y: 3.6)
        )
        p.close()
        return p
    }

    /// Plump, bouncy Maltese cloud-like floppy ear (sits cleanly beside the cheek!).
    private func makeFluffyEarPath(isLeft: Bool) -> NSBezierPath {
        let p = NSBezierPath()
        let s: CGFloat = isLeft ? 1.0 : -1.0
        let x: (CGFloat) -> CGFloat = { dx in 12.0 - s * dx }

        p.move(to: NSPoint(x: x(5.8), y: 5.0))
        // Outer puffy ear curve
        p.curve(
            to: NSPoint(x: x(10.0), y: 9.8),
            controlPoint1: NSPoint(x: x(8.9), y: 4.5),
            controlPoint2: NSPoint(x: x(10.3), y: 6.9)
        )
        // Bottom plump cloud lobe
        p.curve(
            to: NSPoint(x: x(7.2), y: 13.0),
            controlPoint1: NSPoint(x: x(9.8), y: 12.2),
            controlPoint2: NSPoint(x: x(8.7), y: 13.2)
        )
        // Inner ear returning behind cheek
        p.curve(
            to: NSPoint(x: x(5.8), y: 5.0),
            controlPoint1: NSPoint(x: x(5.5), y: 12.7),
            controlPoint2: NSPoint(x: x(4.8), y: 8.0)
        )
        p.close()
        return p
    }

    /// Roomy, plump cartoon dog bone silhouette (clear crisp interior even at 18pt!).
    private func makeKubaiLineBonePath(halfShaft l: CGFloat, shaftHalfH h: CGFloat, knobR r: CGFloat) -> NSBezierPath {
        let p = NSBezierPath()
        let ky = r * 0.72
        let kx = l + r * 0.22

        p.move(to: NSPoint(x: -l * 0.82, y: -h))
        p.line(to: NSPoint(x: l * 0.82, y: -h))

        // Top-right knob
        p.curve(
            to: NSPoint(x: kx + r, y: -ky),
            controlPoint1: NSPoint(x: kx - r * 0.1, y: -ky - r * 1.15),
            controlPoint2: NSPoint(x: kx + r, y: -ky - r * 0.88)
        )
        // Right pinch
        p.curve(
            to: NSPoint(x: kx + r * 0.32, y: 0),
            controlPoint1: NSPoint(x: kx + r, y: -ky * 0.22),
            controlPoint2: NSPoint(x: kx + r * 0.62, y: -0.18)
        )
        // Bottom-right knob
        p.curve(
            to: NSPoint(x: kx + r, y: ky),
            controlPoint1: NSPoint(x: kx + r * 0.62, y: 0.18),
            controlPoint2: NSPoint(x: kx + r, y: ky * 0.22)
        )
        p.curve(
            to: NSPoint(x: l * 0.82, y: h),
            controlPoint1: NSPoint(x: kx + r, y: ky + r * 0.88),
            controlPoint2: NSPoint(x: kx - r * 0.1, y: ky + r * 1.15)
        )

        p.line(to: NSPoint(x: -l * 0.82, y: h))

        // Bottom-left knob
        p.curve(
            to: NSPoint(x: -kx - r, y: ky),
            controlPoint1: NSPoint(x: -kx + r * 0.1, y: ky + r * 1.15),
            controlPoint2: NSPoint(x: -kx - r, y: ky + r * 0.88)
        )
        // Left pinch
        p.curve(
            to: NSPoint(x: -kx - r * 0.32, y: 0),
            controlPoint1: NSPoint(x: -kx - r, y: ky * 0.22),
            controlPoint2: NSPoint(x: -kx - r * 0.62, y: 0.18)
        )
        // Top-left knob
        p.curve(
            to: NSPoint(x: -kx - r, y: -ky),
            controlPoint1: NSPoint(x: -kx - r * 0.62, y: -0.18),
            controlPoint2: NSPoint(x: -kx - r, y: -ky * 0.22)
        )
        p.curve(
            to: NSPoint(x: -l * 0.82, y: -h),
            controlPoint1: NSPoint(x: -kx - r, y: -ky - r * 0.88),
            controlPoint2: NSPoint(x: -kx + r * 0.1, y: -ky - r * 1.15)
        )
        p.close()
        return p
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
