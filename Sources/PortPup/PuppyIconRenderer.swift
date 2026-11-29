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

    /// Triggers Watchdog click animation (~460ms damped spring): door nudges open, puppy perks up, wags ears/tail, and smiles.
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
            let doorSwing = CGFloat(sin(p * .pi * 1.5) * decay * 1.1)
            let pupHopY = CGFloat(-abs(sin(p * .pi * 2.0)) * decay * 0.85)
            let earDeg = CGFloat(sin(p * .pi * 3.0) * decay * 12.0)
            let tailDeg = CGFloat(sin(p * .pi * 4.0) * decay * 18.0)
            let happyEyes = p > 0.08 && p < 0.46

            btn.image = self.renderMenuBarFrame(
                doorSwing: doorSwing,
                pupHopY: pupHopY,
                earWiggleDeg: earDeg,
                tailWagDeg: tailDeg,
                happyEyes: happyEyes,
                colorful: colorful
            )
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
    }

    /// Renders the 24×24 Watchdog icon (half-open door + cute 线条小狗) into a crisp 24×18 menu bar icon.
    func renderMenuBarFrame(
        doorSwing: CGFloat,
        pupHopY: CGFloat,
        earWiggleDeg: CGFloat,
        tailWagDeg: CGFloat,
        happyEyes: Bool,
        colorful: Bool = false
    ) -> NSImage {
        let size = NSSize(width: 24, height: 18)
        let image = NSImage(size: size, flipped: true) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()

            let scale = min(rect.width, rect.height) / 22.8
            let offsetX = (rect.width - 24.0 * scale) / 2.0
            let offsetY = (rect.height - 24.0 * scale) / 2.0
            ctx.translateBy(x: offsetX, y: offsetY)
            ctx.scaleBy(x: scale, y: scale)

            self.drawWatchdogIcon(
                ctx: ctx,
                doorSwing: doorSwing,
                pupHopY: pupHopY,
                earWiggleDeg: earWiggleDeg,
                tailWagDeg: tailWagDeg,
                happyEyes: happyEyes,
                strokeWidth: 1.4,
                colorful: colorful
            )

            ctx.restoreGState()
            return true
        }
        image.isTemplate = !colorful
        return image
    }

    /// Renders the high-res colored Watchdog emblem (half-open cozy doorway + fluffy line-puppy) for Popover & AppIcon.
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
                    NSColor(calibratedRed: 0.99, green: 0.96, blue: 0.91, alpha: 1.0),
                    NSColor(calibratedRed: 0.95, green: 0.89, blue: 0.81, alpha: 1.0)
                ])
                bgGrad?.draw(in: bgPath, angle: 90)

                NSColor(calibratedRed: 0.86, green: 0.77, blue: 0.67, alpha: 0.55).setStroke()
                bgPath.lineWidth = rect.width * 0.012
                bgPath.stroke()
            }

            ctx.saveGState()
            let scale = min(rect.width, rect.height) / 27.5
            let tx = (rect.width - 24.0 * scale) / 2.0
            let ty = (rect.height - 24.0 * scale) / 2.0
            ctx.translateBy(x: tx, y: ty)
            ctx.scaleBy(x: scale, y: scale)

            self.drawWatchdogIcon(
                ctx: ctx,
                doorSwing: 0,
                pupHopY: 0,
                earWiggleDeg: 0,
                tailWagDeg: 0,
                happyEyes: false,
                strokeWidth: 1.35,
                colorful: true
            )

            ctx.restoreGState()
            return true
        }
    }

    // MARK: - Core 24×24 Drawing: 半开的门 + 看门线条小狗

    private func drawWatchdogIcon(
        ctx: CGContext,
        doorSwing: CGFloat,
        pupHopY: CGFloat,
        earWiggleDeg: CGFloat,
        tailWagDeg: CGFloat,
        happyEyes: Bool,
        strokeWidth s: CGFloat,
        colorful: Bool
    ) {
        let inkColor = colorful
            ? NSColor(calibratedRed: 0.19, green: 0.16, blue: 0.15, alpha: 1.0)
            : NSColor.black
        let doorInteriorGlow = NSColor(calibratedRed: 1.0, green: 0.90, blue: 0.60, alpha: 1.0)
        let doorLeafColor = NSColor(calibratedRed: 0.44, green: 0.56, blue: 0.80, alpha: 1.0)
        let knobColor = NSColor(calibratedRed: 1.0, green: 0.84, blue: 0.36, alpha: 1.0)
        let furFill = NSColor(calibratedRed: 1.0, green: 0.996, blue: 0.99, alpha: 1.0)
        let earFill = NSColor(calibratedRed: 0.99, green: 0.965, blue: 0.94, alpha: 1.0)
        let blushColor = NSColor(calibratedRed: 1.0, green: 0.54, blue: 0.63, alpha: 0.58)

        // 1. Half-open Doorway (left side: x 3.2..13.4, y 3.0..20.6)
        let framePath = NSBezierPath()
        framePath.move(to: NSPoint(x: 3.3, y: 20.6))
        framePath.line(to: NSPoint(x: 3.3, y: 4.4))
        framePath.curve(to: NSPoint(x: 4.7, y: 3.0), controlPoint1: NSPoint(x: 3.3, y: 3.5), controlPoint2: NSPoint(x: 3.8, y: 3.0))
        framePath.line(to: NSPoint(x: 11.9, y: 3.0))
        framePath.curve(to: NSPoint(x: 13.3, y: 4.4), controlPoint1: NSPoint(x: 12.8, y: 3.0), controlPoint2: NSPoint(x: 13.3, y: 3.5))
        framePath.line(to: NSPoint(x: 13.3, y: 20.6))

        // Inner door leaf swinging open (hinged neatly inside the left jamb)
        let leafRightX = max(7.0, 9.3 - doorSwing)
        let leafTopY: CGFloat = 4.9 + doorSwing * 0.3
        let leafBotY: CGFloat = 18.7 - doorSwing * 0.3

        let doorLeaf = NSBezierPath()
        doorLeaf.move(to: NSPoint(x: 3.3, y: 20.6))
        doorLeaf.line(to: NSPoint(x: 3.3, y: 4.2))
        doorLeaf.line(to: NSPoint(x: leafRightX, y: leafTopY))
        doorLeaf.line(to: NSPoint(x: leafRightX, y: leafBotY))
        doorLeaf.close()

        if colorful {
            let openingRect = NSBezierPath()
            openingRect.move(to: NSPoint(x: 3.3, y: 20.6))
            openingRect.line(to: NSPoint(x: 3.3, y: 4.4))
            openingRect.curve(to: NSPoint(x: 4.7, y: 3.0), controlPoint1: NSPoint(x: 3.3, y: 3.5), controlPoint2: NSPoint(x: 3.8, y: 3.0))
            openingRect.line(to: NSPoint(x: 11.9, y: 3.0))
            openingRect.curve(to: NSPoint(x: 13.3, y: 4.4), controlPoint1: NSPoint(x: 12.8, y: 3.0), controlPoint2: NSPoint(x: 13.3, y: 3.5))
            openingRect.line(to: NSPoint(x: 13.3, y: 20.6))
            openingRect.close()
            doorInteriorGlow.setFill()
            openingRect.fill()

            doorLeafColor.setFill()
            doorLeaf.fill()
        }

        inkColor.setStroke()
        framePath.lineWidth = s
        framePath.lineCapStyle = .round
        framePath.lineJoinStyle = .round
        framePath.stroke()

        doorLeaf.lineWidth = s
        doorLeaf.lineCapStyle = .round
        doorLeaf.lineJoinStyle = .round
        doorLeaf.stroke()

        // Doorknob dot
        let knobX = leafRightX - 1.75
        let knobY: CGFloat = 11.8
        if colorful {
            knobColor.setFill()
        } else {
            inkColor.setFill()
        }
        NSBezierPath(ovalIn: NSRect(x: knobX - 0.78, y: knobY - 0.78, width: 1.56, height: 1.56)).fill()

        // Threshold floor line
        let floor = NSBezierPath()
        floor.move(to: NSPoint(x: 2.2, y: 20.6))
        floor.line(to: NSPoint(x: 21.8, y: 20.6))
        inkColor.setStroke()
        floor.lineWidth = s
        floor.lineCapStyle = .round
        floor.stroke()

        // 2. Cute Sitting 线条小狗 Guarding the Threshold (right side: x 10.2..22.0)
        ctx.saveGState()
        ctx.translateBy(x: 0, y: pupHopY)

        // 2a. Little wagging tail behind puppy's back
        ctx.saveGState()
        let tailRoot = CGPoint(x: 19.3, y: 18.4)
        ctx.translateBy(x: tailRoot.x, y: tailRoot.y)
        ctx.rotate(by: tailWagDeg * .pi / 180.0)
        ctx.translateBy(x: -tailRoot.x, y: -tailRoot.y)
        let tailPath = NSBezierPath()
        tailPath.move(to: NSPoint(x: 19.1, y: 18.6))
        tailPath.curve(
            to: NSPoint(x: 21.6, y: 15.8),
            controlPoint1: NSPoint(x: 20.7, y: 18.4),
            controlPoint2: NSPoint(x: 21.8, y: 17.1)
        )
        inkColor.setStroke()
        tailPath.lineWidth = s * 0.9
        tailPath.lineCapStyle = .round
        tailPath.stroke()
        ctx.restoreGState()

        // 2b. Sitting puppy body + head drawn as a seamless cute Maltese silhouette!
        let bodyPath = NSBezierPath()
        bodyPath.move(to: NSPoint(x: 13.0, y: 20.6))
        bodyPath.curve(
            to: NSPoint(x: 13.5, y: 14.8),
            controlPoint1: NSPoint(x: 12.8, y: 18.2),
            controlPoint2: NSPoint(x: 13.0, y: 15.8)
        )
        bodyPath.line(to: NSPoint(x: 18.7, y: 14.8))
        bodyPath.curve(
            to: NSPoint(x: 19.2, y: 20.6),
            controlPoint1: NSPoint(x: 19.2, y: 15.8),
            controlPoint2: NSPoint(x: 19.4, y: 18.2)
        )
        bodyPath.close()

        if colorful {
            furFill.setFill()
            bodyPath.fill()
        } else {
            ctx.saveGState()
            ctx.setBlendMode(.clear)
            bodyPath.fill()
            ctx.restoreGState()
        }
        inkColor.setStroke()
        bodyPath.lineWidth = s
        bodyPath.lineCapStyle = .round
        bodyPath.lineJoinStyle = .round
        bodyPath.stroke()

        // Tiny front legs split line
        let pawLine = NSBezierPath()
        pawLine.move(to: NSPoint(x: 16.1, y: 18.4))
        pawLine.line(to: NSPoint(x: 16.1, y: 20.5))
        pawLine.lineWidth = s * 0.72
        pawLine.lineCapStyle = .round
        pawLine.stroke()

        // 2c. Cute Droopy Teardrop Maltese Ears (flaring outward at bottom, hanging beside cheeks!)
        let leftEar = makeGuardPupEar(isLeft: true)
        let rightEar = makeGuardPupEar(isLeft: false)

        drawPupEar(
            ctx: ctx,
            path: leftEar,
            pivot: CGPoint(x: 12.8, y: 8.6),
            angleDeg: earWiggleDeg,
            strokeWidth: s,
            inkColor: inkColor,
            fillColor: colorful ? earFill : nil
        )
        drawPupEar(
            ctx: ctx,
            path: rightEar,
            pivot: CGPoint(x: 19.4, y: 8.6),
            angleDeg: -earWiggleDeg,
            strokeWidth: s,
            inkColor: inkColor,
            fillColor: colorful ? earFill : nil
        )

        // 2d. Bun-shaped Chubby Maltese Head (narrower crown, wider plump cheeks!)
        let headPath = makeGuardPupHead()
        if colorful {
            furFill.setFill()
            headPath.fill()
        } else {
            ctx.saveGState()
            ctx.setBlendMode(.clear)
            headPath.fill()
            headPath.lineWidth = s + 0.55
            headPath.stroke()
            ctx.restoreGState()
        }
        inkColor.setStroke()
        headPath.lineWidth = s
        headPath.lineCapStyle = .round
        headPath.lineJoinStyle = .round
        headPath.stroke()

        // Erase the chin stroke softly over the chest center in colorful mode for that fluffy Maltese look!
        if colorful {
            furFill.setFill()
            let chestBlend = NSBezierPath(ovalIn: NSRect(x: 14.3, y: 14.4, width: 3.6, height: 1.9))
            chestBlend.fill()
        }

        // 2e. Rosy Cheeks (colorful mode)
        if colorful {
            blushColor.setFill()
            NSBezierPath(ovalIn: NSRect(x: 12.2, y: 12.2, width: 1.65, height: 1.0)).fill()
            NSBezierPath(ovalIn: NSRect(x: 18.35, y: 12.2, width: 1.65, height: 1.0)).fill()
        }

        // 2f. Signature Wide-Set Tiny Dot Eyes (or happy ^ ^ on click)
        if happyEyes {
            inkColor.setStroke()
            for cx in [14.2, 18.0] as [CGFloat] {
                let arc = NSBezierPath()
                arc.move(to: NSPoint(x: cx - 0.8, y: 11.4))
                arc.curve(
                    to: NSPoint(x: cx + 0.8, y: 11.4),
                    controlPoint1: NSPoint(x: cx - 0.4, y: 10.2),
                    controlPoint2: NSPoint(x: cx + 0.4, y: 10.2)
                )
                arc.lineWidth = s * 0.72
                arc.lineCapStyle = .round
                arc.stroke()
            }
        } else {
            inkColor.setFill()
            let eyeR: CGFloat = 0.7
            NSBezierPath(ovalIn: NSRect(x: 14.2 - eyeR, y: 11.1 - eyeR, width: eyeR * 2, height: eyeR * 2)).fill()
            NSBezierPath(ovalIn: NSRect(x: 18.0 - eyeR, y: 11.1 - eyeR, width: eyeR * 2, height: eyeR * 2)).fill()
        }

        // 2g. Tiny Cute Nose + Delicate Thin 'w' Puppy Smile
        inkColor.setFill()
        NSBezierPath(ovalIn: NSRect(x: 16.1 - 0.8, y: 12.0 - 0.54, width: 1.6, height: 1.08)).fill()

        let mouth = NSBezierPath()
        mouth.move(to: NSPoint(x: 14.9, y: 13.4))
        mouth.curve(to: NSPoint(x: 16.1, y: 13.25), controlPoint1: NSPoint(x: 15.25, y: 13.95), controlPoint2: NSPoint(x: 15.8, y: 13.85))
        mouth.curve(to: NSPoint(x: 17.3, y: 13.4), controlPoint1: NSPoint(x: 16.4, y: 13.85), controlPoint2: NSPoint(x: 16.95, y: 13.95))
        inkColor.setStroke()
        mouth.lineWidth = s * 0.54
        mouth.lineCapStyle = .round
        mouth.lineJoinStyle = .round
        mouth.stroke()

        ctx.restoreGState()
    }

    private func drawPupEar(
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
            path.lineWidth = s * 1.85
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()

            fillColor.setFill()
            path.fill()
        } else {
            ctx.saveGState()
            ctx.setBlendMode(.clear)
            path.fill()
            path.lineWidth = s + 0.55
            path.stroke()
            ctx.restoreGState()

            inkColor.setStroke()
            path.lineWidth = s
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
        }
        ctx.restoreGState()
    }

    private func makeGuardPupHead() -> NSBezierPath {
        // Maltese bun-shaped head: narrower rounded crown (y 7.6), plump wide cheeks (x 11.6..20.6, y 12.6)
        let p = NSBezierPath()
        p.move(to: NSPoint(x: 16.1, y: 7.6))
        p.curve(
            to: NSPoint(x: 20.5, y: 12.5),
            controlPoint1: NSPoint(x: 18.8, y: 7.6),
            controlPoint2: NSPoint(x: 20.4, y: 10.2)
        )
        p.curve(
            to: NSPoint(x: 16.1, y: 15.4),
            controlPoint1: NSPoint(x: 20.6, y: 14.5),
            controlPoint2: NSPoint(x: 18.8, y: 15.4)
        )
        p.curve(
            to: NSPoint(x: 11.7, y: 12.5),
            controlPoint1: NSPoint(x: 13.4, y: 15.4),
            controlPoint2: NSPoint(x: 11.6, y: 14.5)
        )
        p.curve(
            to: NSPoint(x: 16.1, y: 7.6),
            controlPoint1: NSPoint(x: 11.8, y: 10.2),
            controlPoint2: NSPoint(x: 13.4, y: 7.6)
        )
        p.close()
        return p
    }

    private func makeGuardPupEar(isLeft: Bool) -> NSBezierPath {
        let p = NSBezierPath()
        let s: CGFloat = isLeft ? 1.0 : -1.0
        let x: (CGFloat) -> CGFloat = { dx in 16.1 - s * dx }

        // Droopy puppy ears: attached at upper-sides (x 2.9, y 8.7), flaring outward & drooping down to y 14.2!
        p.move(to: NSPoint(x: x(2.9), y: 8.7))
        p.curve(
            to: NSPoint(x: x(6.1), y: 12.8),
            controlPoint1: NSPoint(x: x(4.7), y: 8.7),
            controlPoint2: NSPoint(x: x(6.0), y: 10.6)
        )
        p.curve(
            to: NSPoint(x: x(4.6), y: 14.5),
            controlPoint1: NSPoint(x: x(6.2), y: 14.0),
            controlPoint2: NSPoint(x: x(5.4), y: 14.6)
        )
        p.curve(
            to: NSPoint(x: x(2.9), y: 8.7),
            controlPoint1: NSPoint(x: x(3.6), y: 14.3),
            controlPoint2: NSPoint(x: x(3.1), y: 11.8)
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
