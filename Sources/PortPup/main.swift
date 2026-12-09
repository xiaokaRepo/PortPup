import AppKit
import Foundation

// Helper CLI flags used by scripts/build_app.sh to render AppIcon.icns / PNG previews
if let flagIdx = CommandLine.arguments.firstIndex(of: "--export-icns"),
   flagIdx + 1 < CommandLine.arguments.count {
    let outPath = CommandLine.arguments[flagIdx + 1]
    exit(PuppyIconRenderer.shared.exportICNS(to: URL(fileURLWithPath: outPath)) ? 0 : 1)
}

if let flagIdx = CommandLine.arguments.firstIndex(of: "--export-app-icon"),
   flagIdx + 1 < CommandLine.arguments.count {
    let outPath = CommandLine.arguments[flagIdx + 1]
    let size = NSSize(width: 1024, height: 1024)
    let img = PuppyIconRenderer.shared.renderEmblemImage(size: size, withBackground: true)
    if let tiff = img.tiffRepresentation,
       let rep = NSBitmapImageRep(data: tiff),
       let png = rep.representation(using: .png, properties: [:]) {
        try? png.write(to: URL(fileURLWithPath: outPath))
        exit(0)
    }
    exit(1)
}

if let flagIdx = CommandLine.arguments.firstIndex(of: "--export-menubar-preview"),
   flagIdx + 1 < CommandLine.arguments.count {
    let outPath = CommandLine.arguments[flagIdx + 1]
    let canvas = NSSize(width: 440, height: 140)
    let img = NSImage(size: canvas, flipped: false) { rect in
        NSColor(calibratedWhite: 0.14, alpha: 1.0).setFill()
        rect.fill()
        let idle = PuppyIconRenderer.shared.renderMenuBarFrame(doorSwing: 0, pupHopY: 0, earWiggleDeg: 0, tailWagDeg: 0, happyEyes: false, colorful: false)
        let anim = PuppyIconRenderer.shared.renderMenuBarFrame(doorSwing: 1.0, pupHopY: -0.8, earWiggleDeg: 10.5, tailWagDeg: 15.0, happyEyes: true, colorful: false)
        let color = PuppyIconRenderer.shared.renderMenuBarFrame(doorSwing: 0, pupHopY: 0, earWiggleDeg: 0, tailWagDeg: 0, happyEyes: false, colorful: true)
        let drawWhite: (NSImage, NSRect) -> Void = { src, dst in
            let tinted = NSImage(size: src.size, flipped: false) { r in
                src.draw(in: r)
                NSColor.white.set()
                r.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: dst)
        }
        // Large 4x previews
        drawWhite(idle, NSRect(x: 18, y: 36, width: 96, height: 72))
        drawWhite(anim, NSRect(x: 126, y: 36, width: 96, height: 72))
        color.draw(in: NSRect(x: 234, y: 36, width: 96, height: 72))
        // Real menu-bar scale previews (24×18)
        drawWhite(idle, NSRect(x: 348, y: 74, width: 24, height: 18))
        drawWhite(anim, NSRect(x: 386, y: 74, width: 24, height: 18))
        color.draw(in: NSRect(x: 348, y: 40, width: 24, height: 18))
        return true
    }
    if let tiff = img.tiffRepresentation,
       let rep = NSBitmapImageRep(data: tiff),
       let png = rep.representation(using: .png, properties: [:]) {
        try? png.write(to: URL(fileURLWithPath: outPath))
        exit(0)
    }
    exit(1)
}

// Helper CLI flag to export a rendered screenshot of the HUD for visual QA
if let flagIdx = CommandLine.arguments.firstIndex(of: "--export-hud-preview"),
   flagIdx + 1 < CommandLine.arguments.count {
    let outPath = CommandLine.arguments[flagIdx + 1]
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)

    let size = NSSize(width: GlassTheme.panelWidth, height: GlassTheme.panelHeight)
    let win = FloatingGlassPanel(contentRect: NSRect(origin: NSPoint(x: -2000, y: -2000), size: size))
    let vc = PopoverViewController()
    win.contentViewController = vc
    win.orderBack(nil)

        let deadline = Date(timeIntervalSinceNow: 0.8)
        while Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
        }
        if CommandLine.arguments.contains("--expand-first") {
            vc.expandFirstVisibleRowForPreview()
        }
        vc.view.layoutSubtreeIfNeeded()

    let canvas = NSSize(width: size.width + 64, height: size.height + 64)
    let outImg = NSImage(size: canvas, flipped: false) { rect in
        // Subtle dark indigo-violet wallpaper backdrop to show off smoked glass edges
        let bgGrad = NSGradient(colors: [
            NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.14, alpha: 1.0),
            NSColor(calibratedRed: 0.15, green: 0.13, blue: 0.25, alpha: 1.0),
            NSColor(calibratedRed: 0.08, green: 0.08, blue: 0.15, alpha: 1.0)
        ])
        bgGrad?.draw(in: rect, angle: -35)

        if let rep = vc.view.bitmapImageRepForCachingDisplay(in: vc.view.bounds) {
            vc.view.cacheDisplay(in: vc.view.bounds, to: rep)
            let destRect = NSRect(x: 32, y: 32, width: size.width, height: size.height)
            NSGraphicsContext.saveGraphicsState()
            let clip = NSBezierPath(
                roundedRect: destRect,
                xRadius: GlassTheme.panelCornerRadius,
                yRadius: GlassTheme.panelCornerRadius
            )
            clip.addClip()
            rep.draw(in: destRect)
            NSGraphicsContext.restoreGraphicsState()
        }
        return true
    }

    if let tiff = outImg.tiffRepresentation,
       let rep = NSBitmapImageRep(data: tiff),
       let png = rep.representation(using: .png, properties: [:]) {
        try? png.write(to: URL(fileURLWithPath: outPath))
        exit(0)
    }
    exit(1)
}

// Helper CLI flag to verify libproc scanning from terminal during testing
if CommandLine.arguments.contains("--dump-ports") {
    let raw = LibProcScanner.shared.scanListeningProcesses()
    let resolved = raw.map { ServiceResolver.shared.resolve($0) }
        .sorted { ($0.category, $0.primaryPort) < ($1.category, $1.primaryPort) }
    for item in resolved {
        let ports = item.endpoints.map { "\($0.address):\($0.port)\($0.isLANExposed ? "[LAN]" : "")" }.joined(separator: ", ")
        let tags = [item.runtimeTag, item.frameworkTag].compactMap { $0 }.joined(separator: "/")
        print("[\(item.category.title)] \(item.displayName) (\(tags)) | PID \(item.pid) | \(item.formattedMemory) | \(ports)")
        print("   sub: \(item.subtitle)")
        if let script = item.scriptPath { print("   script: \(script)") }
        if !item.currentDirectory.isEmpty { print("   cwd: \(item.currentDirectory)") }
        print("   cmd: \(item.commandLine)")
    }
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
