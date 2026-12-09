import AppKit
import Foundation

/// Design tokens for the obsidian Liquid Glass HUD aesthetic.
enum GlassTheme {
    static let panelWidth: CGFloat = 456
    static let panelHeight: CGFloat = 604
    static let panelCornerRadius: CGFloat = 22
    static let cardCornerRadius: CGFloat = 15

    static let textPrimary = NSColor(calibratedWhite: 0.98, alpha: 1.0)
    static let textSecondary = NSColor(calibratedWhite: 0.68, alpha: 1.0)
    static let textMuted = NSColor(calibratedWhite: 0.48, alpha: 1.0)

    static let glassFillSubtle = NSColor(calibratedWhite: 1.0, alpha: 0.055)
    static let glassFillHover = NSColor(calibratedWhite: 1.0, alpha: 0.095)
    static let glassFillActive = NSColor(calibratedWhite: 1.0, alpha: 0.165)
    static let glassFillCard = NSColor(calibratedWhite: 1.0, alpha: 0.07)

    static let hairline = NSColor(calibratedWhite: 1.0, alpha: 0.10)
    static let specularRim = NSColor(calibratedWhite: 1.0, alpha: 0.17)
    static let specularBright = NSColor(calibratedWhite: 1.0, alpha: 0.26)

    static let accentCoral = NSColor(calibratedRed: 0.96, green: 0.36, blue: 0.28, alpha: 1.0)
    static let accentAmber = NSColor(calibratedRed: 0.98, green: 0.63, blue: 0.22, alpha: 1.0)
    static let accentGreen = NSColor(calibratedRed: 0.24, green: 0.84, blue: 0.49, alpha: 1.0)
    static let accentTeal = NSColor(calibratedRed: 0.25, green: 0.84, blue: 0.76, alpha: 1.0)
    static let accentBlue = NSColor(calibratedRed: 0.44, green: 0.68, blue: 1.0, alpha: 1.0)
    static let accentViolet = NSColor(calibratedRed: 0.72, green: 0.56, blue: 0.99, alpha: 1.0)
}

/// Borderless translucent HUD panel that floats cleanly beneath the macOS menu bar.
final class FloatingGlassPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        appearance = NSAppearance(named: .darkAqua)
    }
}

/// Root obsidian smoked-glass backdrop with dark vibrancy, depth gradient, and luminous 1px glass rim.
final class GlassHUDContainerView: NSView {
    private let visualEffect = NSVisualEffectView()
    private let tintLayer = CAGradientLayer()
    private let rimLayer = CAShapeLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        appearance = NSAppearance(named: .darkAqua)
        layer?.cornerRadius = GlassTheme.panelCornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        visualEffect.material = .hudWindow
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.appearance = NSAppearance(named: .darkAqua)
        visualEffect.translatesAutoresizingMaskIntoConstraints = false
        addSubview(visualEffect)

        NSLayoutConstraint.activate([
            visualEffect.topAnchor.constraint(equalTo: topAnchor),
            visualEffect.leadingAnchor.constraint(equalTo: leadingAnchor),
            visualEffect.trailingAnchor.constraint(equalTo: trailingAnchor),
            visualEffect.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        // Top deep obsidian fading slightly toward bottom translucent smoked glass
        tintLayer.colors = [
            NSColor(calibratedRed: 0.03, green: 0.03, blue: 0.05, alpha: 0.82).cgColor,
            NSColor(calibratedRed: 0.05, green: 0.05, blue: 0.08, alpha: 0.70).cgColor,
            NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.14, alpha: 0.54).cgColor
        ]
        tintLayer.locations = [0.0, 0.52, 1.0]
        tintLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        tintLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        visualEffect.wantsLayer = true
        visualEffect.layer?.addSublayer(tintLayer)

        rimLayer.fillColor = NSColor.clear.cgColor
        rimLayer.strokeColor = GlassTheme.specularRim.cgColor
        rimLayer.lineWidth = 1.0
        layer?.addSublayer(rimLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tintLayer.frame = bounds
        let insetRect = bounds.insetBy(dx: 0.5, dy: 0.5)
        rimLayer.frame = bounds
        rimLayer.path = CGPath(
            roundedRect: insetRect,
            cornerWidth: GlassTheme.panelCornerRadius,
            cornerHeight: GlassTheme.panelCornerRadius,
            transform: nil
        )
        CATransaction.commit()
    }
}

/// Circular 28×28 frosted glass icon button matching the reference HUD chrome.
final class GlassCircleButton: NSButton {
    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false
    var isToggledOn: Bool = false {
        didSet { updateAppearance() }
    }

    init(symbolName: String, tooltip: String, target: AnyObject?, action: Selector?) {
        super.init(frame: NSRect(x: 0, y: 0, width: 28, height: 28))
        translatesAutoresizingMaskIntoConstraints = false
        isBordered = false
        bezelStyle = .inline
        title = ""
        image = NSImage(systemSymbolName: symbolName, accessibilityDescription: tooltip)
        symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        toolTip = tooltip
        self.target = target
        self.action = action
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.borderWidth = 0.75

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 28),
            heightAnchor.constraint(equalToConstant: 28)
        ])
        updateAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateAppearance()
    }

    private func updateAppearance() {
        if isToggledOn {
            layer?.backgroundColor = NSColor(calibratedWhite: 1.0, alpha: 0.22).cgColor
            layer?.borderColor = GlassTheme.specularBright.cgColor
            contentTintColor = GlassTheme.textPrimary
        } else if isHovered {
            layer?.backgroundColor = NSColor(calibratedWhite: 1.0, alpha: 0.14).cgColor
            layer?.borderColor = GlassTheme.specularRim.cgColor
            contentTintColor = GlassTheme.textPrimary
        } else {
            layer?.backgroundColor = NSColor(calibratedWhite: 1.0, alpha: 0.075).cgColor
            layer?.borderColor = GlassTheme.hairline.cgColor
            contentTintColor = GlassTheme.textSecondary
        }
    }
}

/// Padded frosted glass capsule pill with crisp leading icon and hover state (matches top category tabs).
final class GlassFilterPillButton: NSControl {
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false
    private var isSelectedState = false
    private var accentColor: NSColor?

    init(tag: Int, symbolName: String, target: AnyObject?, action: Selector?) {
        super.init(frame: .zero)
        self.tag = tag
        self.target = target
        self.action = action
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 0.75

        iconView.translatesAutoresizingMaskIntoConstraints = false
        if let sym = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .medium)
            iconView.image = sym.withSymbolConfiguration(cfg)
        }

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.lineBreakMode = .byClipping

        addSubview(iconView)
        addSubview(titleLabel)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 28),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 13),
            iconView.heightAnchor.constraint(equalToConstant: 13),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 5),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -11),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(text: String, selected: Bool, accent: NSColor? = nil) {
        isSelectedState = selected
        accentColor = accent
        titleLabel.stringValue = text
        titleLabel.font = NSFont.systemFont(ofSize: 11.5, weight: selected ? .semibold : .medium)
        updateAppearance()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateAppearance()
    }

    override func mouseUp(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        if bounds.contains(loc), let action {
            sendAction(action, to: target)
        }
    }

    private func updateAppearance() {
        let fg: NSColor
        let bg: NSColor
        let border: NSColor

        if isSelectedState {
            if let accent = accentColor {
                bg = accent.withAlphaComponent(0.24)
                border = accent.withAlphaComponent(0.45)
                fg = accent
            } else {
                bg = GlassTheme.glassFillActive
                border = GlassTheme.specularBright
                fg = GlassTheme.textPrimary
            }
        } else {
            bg = isHovered ? GlassTheme.glassFillHover : GlassTheme.glassFillSubtle
            border = isHovered ? GlassTheme.specularRim : GlassTheme.hairline
            fg = accentColor ?? (isHovered ? GlassTheme.textPrimary : GlassTheme.textSecondary)
        }

        layer?.backgroundColor = bg.cgColor
        layer?.borderColor = border.cgColor
        iconView.contentTintColor = fg
        titleLabel.textColor = fg
    }
}

/// Padded glass action button (`复制命令`, `目录`, `终端`, `停止`, `强杀`) with guaranteed inner margins so icons never touch borders.
final class GlassActionPillButton: NSControl {
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false
    private var baseTint: NSColor
    private var armedState = false

    init(title: String, symbolName: String, tint: NSColor, target: AnyObject?, action: Selector?) {
        self.baseTint = tint
        super.init(frame: .zero)
        self.target = target
        self.action = action
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 0.75

        iconView.translatesAutoresizingMaskIntoConstraints = false
        if let sym = NSImage(systemSymbolName: symbolName, accessibilityDescription: title) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 9.5, weight: .medium)
            iconView.image = sym.withSymbolConfiguration(cfg)
        }

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.stringValue = title
        titleLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        titleLabel.lineBreakMode = .byClipping
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        addSubview(iconView)
        addSubview(titleLabel)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 23),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6.5),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 11),
            iconView.heightAnchor.constraint(equalToConstant: 11),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 3.5),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6.5),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])

        updateAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setArmed(_ armed: Bool, title: String) {
        armedState = armed
        titleLabel.stringValue = title
        titleLabel.font = NSFont.systemFont(ofSize: 10.5, weight: armed ? .semibold : .medium)
        updateAppearance()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateAppearance()
    }

    override func mouseUp(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        if bounds.contains(loc), let action {
            sendAction(action, to: target)
        }
    }

    private func updateAppearance() {
        if armedState {
            layer?.backgroundColor = GlassTheme.accentCoral.withAlphaComponent(0.32).cgColor
            layer?.borderColor = GlassTheme.accentCoral.withAlphaComponent(0.68).cgColor
            iconView.contentTintColor = .white
            titleLabel.textColor = .white
        } else {
            layer?.backgroundColor = (isHovered ? NSColor(calibratedWhite: 1.0, alpha: 0.14) : NSColor(calibratedWhite: 1.0, alpha: 0.075)).cgColor
            layer?.borderColor = (isHovered ? GlassTheme.specularRim : GlassTheme.hairline).cgColor
            iconView.contentTintColor = baseTint
            titleLabel.textColor = baseTint
        }
    }
}

/// Elevated glass card with subtle vertical sheen and 1px specular border (matches the reference Account card).
final class GlassCardView: NSView {
    private let gradientLayer = CAGradientLayer()

    init(cornerRadius: CGFloat = GlassTheme.cardCornerRadius) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 0.75
        layer?.borderColor = GlassTheme.specularRim.cgColor

        gradientLayer.colors = [
            NSColor(calibratedWhite: 1.0, alpha: 0.105).cgColor,
            NSColor(calibratedWhite: 1.0, alpha: 0.045).cgColor
        ]
        gradientLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        gradientLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        layer?.insertSublayer(gradientLayer, at: 0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradientLayer.frame = bounds
        CATransaction.commit()
    }
}

/// Sleek 6px capsule ratio bar visualizing LAN-exposed, Dev, and App port distribution.
final class PortDistributionBarView: NSView {
    private var lanRatio: CGFloat = 0
    private var devRatio: CGFloat = 0
    private var appRatio: CGFloat = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(lan: Int, dev: Int, app: Int, total: Int) {
        let denom = max(CGFloat(total), 1)
        lanRatio = min(1.0, CGFloat(lan) / denom)
        devRatio = min(1.0 - lanRatio, CGFloat(dev) / denom)
        appRatio = min(1.0 - lanRatio - devRatio, CGFloat(app) / denom)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let r = bounds.height / 2.0
        let trackPath = NSBezierPath(roundedRect: bounds, xRadius: r, yRadius: r)
        NSColor(calibratedWhite: 1.0, alpha: 0.11).setFill()
        trackPath.fill()

        NSGraphicsContext.saveGraphicsState()
        trackPath.addClip()

        var cursorX: CGFloat = 0
        let w = bounds.width

        if lanRatio > 0 {
            let segW = max(10, w * lanRatio)
            let segRect = NSRect(x: cursorX, y: 0, width: segW, height: bounds.height)
            GlassTheme.accentCoral.setFill()
            NSBezierPath(roundedRect: segRect, xRadius: r, yRadius: r).fill()
            cursorX += segW + 2
        }

        if devRatio > 0 && cursorX < w {
            let segW = min(w - cursorX, max(10, w * devRatio))
            let segRect = NSRect(x: cursorX, y: 0, width: segW, height: bounds.height)
            NSColor(calibratedWhite: 0.94, alpha: 0.88).setFill()
            NSBezierPath(roundedRect: segRect, xRadius: r, yRadius: r).fill()
            cursorX += segW + 2
        }

        if appRatio > 0 && cursorX < w {
            let segW = min(w - cursorX, max(8, w * appRatio))
            let segRect = NSRect(x: cursorX, y: 0, width: segW, height: bounds.height)
            NSColor(calibratedWhite: 1.0, alpha: 0.28).setFill()
            NSBezierPath(roundedRect: segRect, xRadius: r, yRadius: r).fill()
        }

        NSGraphicsContext.restoreGraphicsState()
    }
}
