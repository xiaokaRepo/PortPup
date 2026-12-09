import AppKit
import Foundation

protocol ProcessRowViewDelegate: AnyObject {
    func rowDidToggleExpand(pid: pid_t)
    func rowDidTogglePin(_ item: ResolvedProcessItem)
    func rowDidRequestOpenURL(_ url: URL)
    func rowDidRequestCopy(_ text: String, feedback: String)
    func rowDidRequestRevealPath(_ path: String)
    func rowDidRequestOpenTerminal(_ path: String)
    func rowDidRequestHide(_ item: ResolvedProcessItem)
    func rowDidRequestStop(_ item: ResolvedProcessItem, force: Bool)
    func rowDidRequestLaunchTunnel(_ tool: DetectedTunnelTool, port: UInt16)
    func rowDidRequestEditNote(_ item: ResolvedProcessItem)
}

final class ProcessRowView: NSView {
    private let item: ResolvedProcessItem
    private let isExpanded: Bool
    private let isPinned: Bool
    private let lanIPv4: String?
    private let installedTunnelTools: [DetectedTunnelTool]
    private weak var delegate: ProcessRowViewDelegate?

    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false
    private var awaitingForceKillConfirm = false
    private var forceKillButton: GlassActionPillButton?

    private let headerContainer = NSView()
    private let quickStopButton = NSButton()
    private let chevronLabel = NSTextField(labelWithString: "")

    init(
        item: ResolvedProcessItem,
        isExpanded: Bool,
        isPinned: Bool,
        lanIPv4: String?,
        installedTunnelTools: [DetectedTunnelTool],
        delegate: ProcessRowViewDelegate?
    ) {
        self.item = item
        self.isExpanded = isExpanded
        self.isPinned = isPinned
        self.lanIPv4 = lanIPv4
        self.installedTunnelTools = installedTunnelTools
        self.delegate = delegate
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 0.75
        layer?.borderColor = NSColor.clear.cgColor
        setupUI()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateHighlightAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateHighlightAppearance()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateHighlightAppearance()
    }

    private func updateHighlightAppearance() {
        if isExpanded {
            layer?.backgroundColor = NSColor(calibratedWhite: 1.0, alpha: 0.075).cgColor
            layer?.borderColor = GlassTheme.specularRim.cgColor
        } else if isHovered {
            layer?.backgroundColor = NSColor(calibratedWhite: 1.0, alpha: 0.055).cgColor
            layer?.borderColor = GlassTheme.hairline.cgColor
        } else {
            layer?.backgroundColor = NSColor(calibratedWhite: 1.0, alpha: 0.025).cgColor
            layer?.borderColor = NSColor(calibratedWhite: 1.0, alpha: 0.045).cgColor
        }
        quickStopButton.isHidden = item.isSystemProtected || (!isHovered && !isExpanded)
    }

    private func setupUI() {
        let rootStack = NSStackView()
        rootStack.orientation = .vertical
        rootStack.alignment = .leading
        rootStack.spacing = 0
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rootStack)

        NSLayoutConstraint.activate([
            rootStack.topAnchor.constraint(equalTo: topAnchor),
            rootStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            rootStack.trailingAnchor.constraint(equalTo: trailingAnchor),
            rootStack.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        buildHeaderRow()
        rootStack.addArrangedSubview(headerContainer)
        headerContainer.widthAnchor.constraint(equalTo: rootStack.widthAnchor).isActive = true

        if isExpanded {
            let drawer = buildDetailDrawer()
            rootStack.addArrangedSubview(drawer)
            drawer.widthAnchor.constraint(equalTo: rootStack.widthAnchor).isActive = true
        }

        updateHighlightAppearance()
    }

    private func buildHeaderRow() {
        headerContainer.translatesAutoresizingMaskIntoConstraints = false

        let clickGesture = NSClickGestureRecognizer(target: self, action: #selector(handleHeaderClick))
        headerContainer.addGestureRecognizer(clickGesture)

        // 1. Port column (fixed compact width)
        let portStack = NSStackView()
        portStack.orientation = .horizontal
        portStack.alignment = .centerY
        portStack.spacing = 4
        portStack.translatesAutoresizingMaskIntoConstraints = false

        let portLabel = NSTextField(labelWithString: "\(item.primaryPort)")
        portLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 13.5, weight: .bold)
        portLabel.textColor = GlassTheme.textPrimary
        portLabel.lineBreakMode = .byClipping
        portStack.addArrangedSubview(portLabel)

        let extraPorts = item.uniquePorts.count - 1
        if extraPorts > 0 {
            let morePill = makePill(text: "+\(extraPorts)", bg: NSColor(calibratedWhite: 1.0, alpha: 0.11), fg: GlassTheme.textSecondary)
            portStack.addArrangedSubview(morePill)
        }

        // 2. Icon badge (24×24)
        let iconView = makeProcessIconView()
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 24),
            iconView.heightAnchor.constraint(equalToConstant: 24)
        ])

        // 3. Title + Tags + Subtitle column
        let textStack = NSStackView()
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false

        let titleRow = NSStackView()
        titleRow.orientation = .horizontal
        titleRow.alignment = .centerY
        titleRow.spacing = 5

        let titleLabel = NSTextField(labelWithString: item.displayName)
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = GlassTheme.textPrimary
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleRow.addArrangedSubview(titleLabel)

        if isPinned {
            titleRow.addArrangedSubview(makePill(
                text: "PIN",
                bg: GlassTheme.accentAmber.withAlphaComponent(0.24),
                fg: GlassTheme.accentAmber
            ))
        }
        if item.isRecentlyStarted && item.category != .system {
            titleRow.addArrangedSubview(makePill(
                text: "NEW",
                bg: GlassTheme.accentGreen.withAlphaComponent(0.22),
                fg: GlassTheme.accentGreen
            ))
        }
        if let runtime = item.runtimeTag, item.category == .devService {
            let (bg, fg) = runtimeBadgeColors(runtime)
            titleRow.addArrangedSubview(makePill(text: runtime, bg: bg, fg: fg))
        }
        if let fw = item.frameworkTag {
            titleRow.addArrangedSubview(makePill(
                text: fw,
                bg: GlassTheme.accentViolet.withAlphaComponent(0.22),
                fg: GlassTheme.accentViolet
            ))
        }
        if item.hasLANExposure {
            titleRow.addArrangedSubview(makePill(
                text: "LAN",
                bg: GlassTheme.accentAmber.withAlphaComponent(0.22),
                fg: GlassTheme.accentAmber
            ))
        }
        if PortPupSettings.shared.showActiveConnections && item.totalActiveConnections > 0 {
            let connLabel = L10n.t("\(item.totalActiveConnections) 连接", "\(item.totalActiveConnections) conn")
            titleRow.addArrangedSubview(makePill(
                text: connLabel,
                bg: GlassTheme.accentTeal.withAlphaComponent(0.20),
                fg: GlassTheme.accentTeal
            ))
        }

        let noteText = PortPupSettings.shared.note(for: item.pinSignature)
        let combinedSubtitle = noteText.map { "📝 \($0) · \(item.subtitle)" } ?? item.subtitle

        let subtitleLabel = NSTextField(labelWithString: combinedSubtitle)
        subtitleLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        subtitleLabel.textColor = noteText != nil ? GlassTheme.accentAmber.withAlphaComponent(0.9) : GlassTheme.textSecondary
        subtitleLabel.lineBreakMode = .byTruncatingMiddle
        subtitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        textStack.addArrangedSubview(titleRow)
        textStack.addArrangedSubview(subtitleLabel)

        // 4. Right side: Memory+Uptime / Quick Stop / Chevron
        let rightStack = NSStackView()
        rightStack.orientation = .horizontal
        rightStack.alignment = .centerY
        rightStack.spacing = 5
        rightStack.translatesAutoresizingMaskIntoConstraints = false

        let metaText: String = {
            var parts: [String] = []
            if item.residentMemoryBytes > 0 { parts.append(item.formattedMemory) }
            if !item.formattedUptime.isEmpty { parts.append(item.formattedUptime) }
            return parts.joined(separator: " · ")
        }()
        if !metaText.isEmpty {
            let metaLabel = NSTextField(labelWithString: metaText)
            metaLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
            metaLabel.textColor = GlassTheme.textMuted
            metaLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
            rightStack.addArrangedSubview(metaLabel)
        }

        if !item.isSystemProtected {
            quickStopButton.bezelStyle = .inline
            quickStopButton.isBordered = false
            quickStopButton.image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: "停止进程")
            quickStopButton.contentTintColor = GlassTheme.accentCoral
            quickStopButton.toolTip = L10n.t("优雅停止进程 (SIGTERM)", "Graceful stop (SIGTERM)")
            quickStopButton.target = self
            quickStopButton.action = #selector(handleQuickStop)
            quickStopButton.isHidden = !isExpanded
            NSLayoutConstraint.activate([
                quickStopButton.widthAnchor.constraint(equalToConstant: 18),
                quickStopButton.heightAnchor.constraint(equalToConstant: 18)
            ])
            rightStack.addArrangedSubview(quickStopButton)
        }

        chevronLabel.stringValue = isExpanded ? "⌄" : "›"
        chevronLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        chevronLabel.textColor = GlassTheme.textMuted
        rightStack.addArrangedSubview(chevronLabel)

        headerContainer.addSubview(portStack)
        headerContainer.addSubview(iconView)
        headerContainer.addSubview(textStack)
        headerContainer.addSubview(rightStack)

        NSLayoutConstraint.activate([
            headerContainer.heightAnchor.constraint(greaterThanOrEqualToConstant: 46),

            portStack.leadingAnchor.constraint(equalTo: headerContainer.leadingAnchor, constant: 10),
            portStack.centerYAnchor.constraint(equalTo: headerContainer.centerYAnchor),
            portStack.widthAnchor.constraint(equalToConstant: 74),

            iconView.leadingAnchor.constraint(equalTo: portStack.trailingAnchor, constant: 4),
            iconView.centerYAnchor.constraint(equalTo: headerContainer.centerYAnchor),

            textStack.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 9),
            textStack.topAnchor.constraint(equalTo: headerContainer.topAnchor, constant: 7),
            textStack.bottomAnchor.constraint(equalTo: headerContainer.bottomAnchor, constant: -7),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: rightStack.leadingAnchor, constant: -8),

            rightStack.trailingAnchor.constraint(equalTo: headerContainer.trailingAnchor, constant: -10),
            rightStack.centerYAnchor.constraint(equalTo: headerContainer.centerYAnchor)
        ])
    }

    private func buildDetailDrawer() -> NSView {
        let wrapper = NSView()
        wrapper.translatesAutoresizingMaskIntoConstraints = false

        let card = NSView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.cornerCurve = .continuous
        card.layer?.backgroundColor = NSColor(calibratedWhite: 0.0, alpha: 0.30).cgColor
        card.layer?.borderWidth = 0.75
        card.layer?.borderColor = GlassTheme.hairline.cgColor
        wrapper.addSubview(card)

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: wrapper.topAnchor, constant: 2),
            card.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor, constant: 8),
            card.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor, constant: -8),
            card.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor, constant: -8)
        ])

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 9),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -9)
        ])

        // 1. Listening endpoints list (with Open & Copy per port!)
        for ep in item.endpoints {
            let epRow = NSStackView()
            epRow.orientation = .horizontal
            epRow.alignment = .centerY
            epRow.spacing = 6

            let dot = NSTextField(labelWithString: "●")
            dot.font = NSFont.systemFont(ofSize: 8)
            dot.textColor = ep.isLANExposed ? GlassTheme.accentAmber : GlassTheme.accentGreen

            let addrLabel = NSTextField(labelWithString: "\(ep.displayAddress):\(ep.port)")
            addrLabel.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .medium)
            addrLabel.textColor = GlassTheme.textPrimary

            let scopeText: String = {
                if PortPupSettings.shared.showActiveConnections,
                   let conns = item.activeConnectionsByPort[ep.port],
                   conns > 0 {
                    return "\(ep.scopeLabel) · \(conns) " + L10n.t("活跃", "active")
                }
                return ep.scopeLabel
            }()
            let scopeLabel = NSTextField(labelWithString: scopeText)
            scopeLabel.font = NSFont.systemFont(ofSize: 10.5)
            scopeLabel.textColor = ep.isLANExposed ? GlassTheme.accentAmber : GlassTheme.textMuted

            let spacer = NSView()
            spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

            let openBtn = makeSmallActionButton(title: L10n.btnOpen, symbol: "safari", tint: GlassTheme.accentBlue)
            openBtn.tag = Int(ep.port)
            openBtn.target = self
            openBtn.action = #selector(handleOpenPort(_:))

            let copyPortBtn = makeSmallActionButton(title: L10n.btnCopy, symbol: "doc.on.doc", tint: GlassTheme.textSecondary)
            copyPortBtn.tag = Int(ep.port)
            copyPortBtn.target = self
            copyPortBtn.action = #selector(handleCopyPortURL(_:))

            epRow.addArrangedSubview(dot)
            epRow.addArrangedSubview(addrLabel)
            epRow.addArrangedSubview(scopeLabel)
            epRow.addArrangedSubview(spacer)
            if ep.isLANExposed, let lanIPv4 {
                let copyLANBtn = makeSmallActionButton(title: L10n.btnCopyLAN, symbol: "wifi", tint: GlassTheme.accentAmber)
                copyLANBtn.tag = Int(ep.port)
                copyLANBtn.toolTip = "http://\(lanIPv4):\(ep.port)"
                copyLANBtn.target = self
                copyLANBtn.action = #selector(handleCopyLANURL(_:))
                epRow.addArrangedSubview(copyLANBtn)
            }
            epRow.addArrangedSubview(openBtn)
            epRow.addArrangedSubview(copyPortBtn)

            stack.addArrangedSubview(epRow)
            epRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        // Divider
        let sep = NSView()
        sep.translatesAutoresizingMaskIntoConstraints = false
        sep.wantsLayer = true
        sep.layer?.backgroundColor = GlassTheme.hairline.cgColor
        sep.heightAnchor.constraint(equalToConstant: 0.75).isActive = true
        stack.addArrangedSubview(sep)
        sep.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // 2. Rich metadata rows (especially solving Node.js visibility!)
        if let pkg = item.packageName {
            var pkgText = pkg
            if let ver = item.packageVersion, !ver.isEmpty {
                pkgText += " v\(ver)"
            }
            if let desc = item.packageDescription, !desc.isEmpty {
                pkgText += " — \(desc)"
            }
            addMetaRow(to: stack, label: L10n.metaPackage, value: pkgText, monospaced: false)
        }

        if let scriptPath = item.scriptPath, !scriptPath.isEmpty {
            addMetaRow(to: stack, label: L10n.metaScript, value: abbreviateHome(scriptPath), monospaced: true)
        }

        if !item.currentDirectory.isEmpty {
            addMetaRow(to: stack, label: L10n.metaCwd, value: abbreviateHome(item.currentDirectory), monospaced: true)
        }

        if !item.commandLine.isEmpty {
            addMetaRow(to: stack, label: L10n.metaCmd, value: abbreviateHome(item.commandLine), monospaced: true, maxLines: 4)
        }

        if !item.parentChain.isEmpty {
            let chainText = item.parentChain.reversed().map { "\($0.name)(\($0.pid))" }.joined(separator: " → ")
                + " → \(item.processName)(\(item.pid))"
            addMetaRow(to: stack, label: L10n.metaChain, value: chainText, monospaced: false)
        }

        if !item.dockerBindings.isEmpty {
            let dockerText = item.dockerBindings
                .map { "\($0.containerName) (\($0.image) · \($0.publicPort)→\($0.privatePort))" }
                .joined(separator: ", ")
            addMetaRow(to: stack, label: L10n.metaDocker, value: dockerText, monospaced: false, maxLines: 3)
        }

        if let customNote = PortPupSettings.shared.note(for: item.pinSignature) {
            addMetaRow(to: stack, label: L10n.metaNote, value: customNote, monospaced: false)
        }

        var statusParts: [String] = ["PID \(item.pid)"]
        if item.residentMemoryBytes > 0 { statusParts.append(L10n.t("内存 \(item.formattedMemory)", "RAM \(item.formattedMemory)")) }
        if !item.formattedUptime.isEmpty { statusParts.append(L10n.t("运行 \(item.formattedUptime)", "Up \(item.formattedUptime)")) }

        let statusRow = NSStackView()
        statusRow.orientation = .horizontal
        statusRow.alignment = .centerY
        statusRow.spacing = 6
        let keyLabel = NSTextField(labelWithString: L10n.metaStatus)
        keyLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        keyLabel.textColor = GlassTheme.textMuted
        keyLabel.alignment = .right
        keyLabel.widthAnchor.constraint(equalToConstant: 48).isActive = true

        let statusValLabel = NSTextField(labelWithString: statusParts.joined(separator: " · "))
        statusValLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        statusValLabel.textColor = GlassTheme.textSecondary
        statusRow.addArrangedSubview(keyLabel)
        statusRow.addArrangedSubview(statusValLabel)

        let statusSpacer = NSView()
        statusSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        statusRow.addArrangedSubview(statusSpacer)

        if PortPupSettings.shared.enableCustomNotes {
            let noteBtn = makeSmallActionButton(
                title: PortPupSettings.shared.note(for: item.pinSignature) != nil ? L10n.t("改备注", "Edit Note") : L10n.btnEditNote,
                symbol: "square.and.pencil",
                tint: GlassTheme.accentAmber
            )
            noteBtn.target = self
            noteBtn.action = #selector(handleEditNote)
            statusRow.addArrangedSubview(noteBtn)
        }

        stack.addArrangedSubview(statusRow)
        statusRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // 3. Action bar
        let actionBar = NSStackView()
        actionBar.orientation = .horizontal
        actionBar.alignment = .centerY
        actionBar.spacing = 4
        actionBar.edgeInsets = NSEdgeInsets(top: 3, left: 0, bottom: 0, right: 0)

        let copyCmdBtn = makePillButton(title: L10n.btnCopyCmd, symbol: "doc.on.doc", tint: GlassTheme.textPrimary, action: #selector(handleCopyCommand))
        actionBar.addArrangedSubview(copyCmdBtn)

        let revealPath = item.projectRoot ?? (!item.currentDirectory.isEmpty ? item.currentDirectory : nil)
        if revealPath != nil {
            let revealBtn = makePillButton(title: L10n.btnFinder, symbol: "folder", tint: GlassTheme.textPrimary, action: #selector(handleRevealDir))
            actionBar.addArrangedSubview(revealBtn)

            let termBtn = makePillButton(title: L10n.btnTerminal, symbol: "terminal", tint: GlassTheme.textPrimary, action: #selector(handleOpenTerminal))
            actionBar.addArrangedSubview(termBtn)
        }

        let pinBtn = makePillButton(
            title: isPinned ? L10n.btnPinned : L10n.btnPin,
            symbol: isPinned ? "pin.fill" : "pin",
            tint: isPinned ? GlassTheme.accentAmber : GlassTheme.textSecondary,
            action: #selector(handleTogglePin)
        )
        actionBar.addArrangedSubview(pinBtn)

        let hideBtn = makePillButton(title: L10n.btnHide, symbol: "eye.slash", tint: GlassTheme.textSecondary, action: #selector(handleHide))
        actionBar.addArrangedSubview(hideBtn)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        actionBar.addArrangedSubview(spacer)

        if !item.isSystemProtected {
            let stopBtn = makePillButton(title: L10n.btnStop, symbol: "stop.fill", tint: GlassTheme.accentAmber, action: #selector(handleGracefulStop))
            stopBtn.toolTip = L10n.t("发送 SIGTERM 优雅关闭进程", "Graceful stop (SIGTERM)")
            actionBar.addArrangedSubview(stopBtn)

            let killBtn = makePillButton(title: L10n.btnKill, symbol: "xmark.octagon.fill", tint: GlassTheme.accentCoral, action: #selector(handleForceKill))
            killBtn.toolTip = L10n.t("发送 SIGKILL 强制结束进程（需二次确认）", "Force kill (SIGKILL, click twice)")
            forceKillButton = killBtn
            actionBar.addArrangedSubview(killBtn)
        } else {
            let sysHint = NSTextField(labelWithString: L10n.protectedProcess)
            sysHint.font = NSFont.systemFont(ofSize: 10.5)
            sysHint.textColor = GlassTheme.textMuted
            actionBar.addArrangedSubview(sysHint)
        }

        stack.addArrangedSubview(actionBar)
        actionBar.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        if !item.isSystemProtected && !installedTunnelTools.isEmpty {
            let tunnelBar = buildTunnelHintStrip()
            stack.addArrangedSubview(tunnelBar)
            tunnelBar.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        return wrapper
    }

    private func buildTunnelHintStrip() -> NSView {
        let strip = NSView()
        strip.translatesAutoresizingMaskIntoConstraints = false
        strip.wantsLayer = true
        strip.layer?.cornerRadius = 8
        strip.layer?.cornerCurve = .continuous
        strip.layer?.backgroundColor = GlassTheme.accentTeal.withAlphaComponent(0.10).cgColor
        strip.layer?.borderWidth = 0.75
        strip.layer?.borderColor = GlassTheme.accentTeal.withAlphaComponent(0.24).cgColor

        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        strip.addSubview(row)

        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: strip.topAnchor, constant: 4),
            row.bottomAnchor.constraint(equalTo: strip.bottomAnchor, constant: -4),
            row.leadingAnchor.constraint(equalTo: strip.leadingAnchor, constant: 8),
            row.trailingAnchor.constraint(equalTo: strip.trailingAnchor, constant: -6)
        ])

        if let sym = NSImage(systemSymbolName: "point.3.connected.trianglepath.dotted", accessibilityDescription: nil) {
            let imgView = NSImageView(image: sym)
            imgView.contentTintColor = GlassTheme.accentTeal
            imgView.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                imgView.widthAnchor.constraint(equalToConstant: 12),
                imgView.heightAnchor.constraint(equalToConstant: 12)
            ])
            row.addArrangedSubview(imgView)
        }

        let toolNames = installedTunnelTools.map { $0.kind.displayName }.joined(separator: " · ")
        let hintLabel = NSTextField(labelWithString: L10n.t("已检测到 \(toolNames)", "Detected \(toolNames)"))
        hintLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        hintLabel.textColor = GlassTheme.textSecondary
        hintLabel.lineBreakMode = .byTruncatingTail
        hintLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(hintLabel)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(spacer)

        let tunnelBtn = makeSmallActionButton(title: L10n.btnTunnel, symbol: "arrow.up.forward.app", tint: GlassTheme.accentTeal)
        tunnelBtn.toolTip = L10n.t("使用本机已安装的隧道工具分享端口 :\(item.primaryPort)", "Share port :\(item.primaryPort) using local tunnel CLI")
        tunnelBtn.target = self
        tunnelBtn.action = #selector(handleOpenTunnelMenu(_:))
        row.addArrangedSubview(tunnelBtn)

        return strip
    }

    private func addMetaRow(to stack: NSStackView, label: String, value: String, monospaced: Bool, maxLines: Int = 2) {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 6

        let keyLabel = NSTextField(labelWithString: label)
        keyLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        keyLabel.textColor = GlassTheme.textMuted
        keyLabel.alignment = .right
        keyLabel.widthAnchor.constraint(equalToConstant: 48).isActive = true

        let valLabel = NSTextField(wrappingLabelWithString: value)
        valLabel.font = monospaced
            ? NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular)
            : NSFont.systemFont(ofSize: 11, weight: .regular)
        valLabel.textColor = GlassTheme.textSecondary
        valLabel.maximumNumberOfLines = maxLines
        valLabel.lineBreakMode = .byTruncatingTail
        valLabel.isSelectable = true
        valLabel.toolTip = value
        valLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        row.addArrangedSubview(keyLabel)
        row.addArrangedSubview(valLabel)

        stack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private static let tinyAppIconCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 40
        return cache
    }()

    private func makeProcessIconView() -> NSView {
        if let iconPath = item.iconPath, !iconPath.isEmpty {
            let imgView = NSImageView()
            imgView.image = Self.cachedTinyAppIcon(for: iconPath)
            imgView.imageScaling = .scaleProportionallyUpOrDown
            return imgView
        }

        // Crisp color-coded monogram/symbol badge for Node, Python, Go, Rust, DB, etc.
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 6

        let (bg, fg, glyph): (NSColor, NSColor, String) = {
            switch item.runtimeTag {
            case "Node": return (NSColor.systemGreen.withAlphaComponent(0.18), .systemGreen, "{}")
            case "Bun": return (NSColor.systemPink.withAlphaComponent(0.18), .systemPink, "Bn")
            case "Deno": return (NSColor.systemTeal.withAlphaComponent(0.18), .systemTeal, "Dn")
            case "Python": return (NSColor.systemBlue.withAlphaComponent(0.18), .systemBlue, "Py")
            case "Go": return (NSColor.systemCyan.withAlphaComponent(0.18), .systemCyan, "Go")
            case "Rust": return (NSColor.systemOrange.withAlphaComponent(0.18), .systemOrange, "Rs")
            case "Java": return (NSColor.systemRed.withAlphaComponent(0.16), .systemRed, "Jv")
            case "DB", "Cache": return (NSColor.systemPurple.withAlphaComponent(0.18), .systemPurple, "DB")
            case "Docker": return (NSColor.systemBlue.withAlphaComponent(0.18), .systemBlue, "Dk")
            case "AI": return (NSColor.systemIndigo.withAlphaComponent(0.2), .systemIndigo, "AI")
            case "Proxy", "Tunnel", "VPN": return (NSColor.systemTeal.withAlphaComponent(0.18), .systemTeal, "⇄")
            case "系统": return (NSColor.labelColor.withAlphaComponent(0.08), .secondaryLabelColor, "⚙")
            default: return (NSColor.labelColor.withAlphaComponent(0.10), .secondaryLabelColor, "⚡")
            }
        }()

        container.layer?.backgroundColor = bg.cgColor
        let label = NSTextField(labelWithString: glyph)
        label.font = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .bold)
        label.textColor = fg
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])
        return container
    }

    /// Downsamples .icns into a tiny 24x24 image once so CoreUI/Quartz never retains 1024px backing buffers.
    private static func cachedTinyAppIcon(for path: String) -> NSImage {
        if let cached = tinyAppIconCache.object(forKey: path as NSString) {
            return cached
        }
        let targetSize = NSSize(width: 24, height: 24)
        let source = NSWorkspace.shared.icon(forFile: path)
        let thumb = NSImage(size: targetSize, flipped: false) { rect in
            source.draw(in: rect, from: .zero, operation: .copy, fraction: 1.0)
            return true
        }
        tinyAppIconCache.setObject(thumb, forKey: path as NSString)
        return thumb
    }

    private func runtimeBadgeColors(_ runtime: String) -> (NSColor, NSColor) {
        switch runtime {
        case "Node": return (NSColor.systemGreen.withAlphaComponent(0.16), .systemGreen)
        case "Python": return (NSColor.systemBlue.withAlphaComponent(0.16), .systemBlue)
        case "Go": return (NSColor.systemCyan.withAlphaComponent(0.16), .systemCyan)
        case "Rust": return (NSColor.systemOrange.withAlphaComponent(0.16), .systemOrange)
        case "DB", "Cache": return (NSColor.systemPurple.withAlphaComponent(0.16), .systemPurple)
        default: return (NSColor.labelColor.withAlphaComponent(0.08), .secondaryLabelColor)
        }
    }

    private func makePill(text: String, bg: NSColor, fg: NSColor) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.cornerRadius = 4
        view.layer?.backgroundColor = bg.cgColor

        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 9.5, weight: .semibold)
        label.textColor = fg
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: view.topAnchor, constant: 1.5),
            label.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -1.5),
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 5),
            label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -5)
        ])
        return view
    }

    private func makeSmallActionButton(title: String, symbol: String, tint: NSColor) -> NSButton {
        let btn = NSButton(title: "", target: nil, action: nil)
        btn.bezelStyle = .inline
        btn.isBordered = false
        btn.contentTintColor = tint
        btn.attributedTitle = NSAttributedString(
            string: " \(title)",
            attributes: [
                .font: NSFont.systemFont(ofSize: 10.5, weight: .medium),
                .foregroundColor: tint
            ]
        )
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 10, weight: .medium)
            btn.image = img.withSymbolConfiguration(cfg)
            btn.imagePosition = .imageLeading
        }
        return btn
    }

    private func makePillButton(title: String, symbol: String, tint: NSColor, action: Selector) -> GlassActionPillButton {
        GlassActionPillButton(title: title, symbolName: symbol, tint: tint, target: self, action: action)
    }

    private func abbreviateHome(_ path: String) -> String {
        let home = NSHomeDirectory()
        if path.hasPrefix(home) {
            return "~" + String(path.dropFirst(home.count))
        }
        return path
    }

    // Right-click context menu on row for quick power actions without expanding
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        let port = item.primaryPort

        let openItem = NSMenuItem(title: L10n.t("在浏览器打开 :\(port)", "Open :\(port) in Browser"), action: #selector(handleContextOpenPrimary), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let copyItem = NSMenuItem(title: L10n.t("复制 http://127.0.0.1:\(port)", "Copy http://127.0.0.1:\(port)"), action: #selector(handleContextCopyPrimary), keyEquivalent: "")
        copyItem.target = self
        menu.addItem(copyItem)

        if item.hasLANExposure, let lanIPv4 {
            let copyLAN = NSMenuItem(title: L10n.t("复制局域网 http://\(lanIPv4):\(port)", "Copy http://\(lanIPv4):\(port)"), action: #selector(handleContextCopyLAN), keyEquivalent: "")
            copyLAN.target = self
            menu.addItem(copyLAN)
        }

        menu.addItem(.separator())

        let pinItem = NSMenuItem(title: isPinned ? L10n.btnPinned : L10n.btnPin, action: #selector(handleTogglePin), keyEquivalent: "")
        pinItem.target = self
        menu.addItem(pinItem)

        if PortPupSettings.shared.enableCustomNotes {
            let noteItem = NSMenuItem(title: L10n.t("添加/修改备注…", "Add / Edit Note…"), action: #selector(handleEditNote), keyEquivalent: "")
            noteItem.target = self
            menu.addItem(noteItem)
        }

        let cmdItem = NSMenuItem(title: L10n.btnCopyCmd, action: #selector(handleCopyCommand), keyEquivalent: "")
        cmdItem.target = self
        menu.addItem(cmdItem)

        if !item.isSystemProtected {
            menu.addItem(.separator())
            let stopItem = NSMenuItem(title: L10n.t("停止进程 (SIGTERM)", "Stop (SIGTERM)"), action: #selector(handleGracefulStop), keyEquivalent: "")
            stopItem.target = self
            menu.addItem(stopItem)
        }
        return menu
    }

    // MARK: - Actions

    @objc private func handleHeaderClick() {
        delegate?.rowDidToggleExpand(pid: item.pid)
    }

    @objc private func handleContextOpenPrimary() {
        if let url = URL(string: "http://127.0.0.1:\(item.primaryPort)") {
            delegate?.rowDidRequestOpenURL(url)
        }
    }

    @objc private func handleContextCopyPrimary() {
        let u = "http://127.0.0.1:\(item.primaryPort)"
        delegate?.rowDidRequestCopy(u, feedback: L10n.t("已复制 \(u)", "Copied \(u)"))
    }

    @objc private func handleContextCopyLAN() {
        guard let lanIPv4 else { return }
        let u = "http://\(lanIPv4):\(item.primaryPort)"
        delegate?.rowDidRequestCopy(u, feedback: L10n.t("已复制局域网地址 \(u)", "Copied LAN \(u)"))
    }

    @objc private func handleQuickStop() {
        delegate?.rowDidRequestStop(item, force: false)
    }

    @objc private func handleGracefulStop() {
        delegate?.rowDidRequestStop(item, force: false)
    }

    @objc private func handleForceKill() {
        if awaitingForceKillConfirm {
            awaitingForceKillConfirm = false
            delegate?.rowDidRequestStop(item, force: true)
        } else {
            awaitingForceKillConfirm = true
            forceKillButton?.setArmed(true, title: L10n.btnKillConfirm)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                guard let self, self.awaitingForceKillConfirm else { return }
                self.awaitingForceKillConfirm = false
                self.forceKillButton?.setArmed(false, title: L10n.btnKill)
            }
        }
    }

    @objc private func handleOpenPort(_ sender: NSButton) {
        let port = sender.tag
        if let url = URL(string: "http://127.0.0.1:\(port)") {
            delegate?.rowDidRequestOpenURL(url)
        }
    }

    @objc private func handleCopyPortURL(_ sender: NSButton) {
        let port = sender.tag
        let urlStr = "http://127.0.0.1:\(port)"
        delegate?.rowDidRequestCopy(urlStr, feedback: L10n.t("已复制 \(urlStr)", "Copied \(urlStr)"))
    }

    @objc private func handleCopyLANURL(_ sender: NSButton) {
        guard let lanIPv4 else { return }
        let port = sender.tag
        let urlStr = "http://\(lanIPv4):\(port)"
        delegate?.rowDidRequestCopy(urlStr, feedback: L10n.t("已复制局域网地址 \(urlStr)", "Copied LAN \(urlStr)"))
    }

    @objc private func handleTogglePin() {
        delegate?.rowDidTogglePin(item)
    }

    @objc private func handleCopyCommand() {
        delegate?.rowDidRequestCopy(item.commandLine, feedback: L10n.toastCopiedCmd)
    }

    @objc private func handleRevealDir() {
        let target = item.projectRoot ?? item.currentDirectory
        if !target.isEmpty {
            delegate?.rowDidRequestRevealPath(target)
        }
    }

    @objc private func handleOpenTerminal() {
        let target = item.projectRoot ?? item.currentDirectory
        if !target.isEmpty {
            delegate?.rowDidRequestOpenTerminal(target)
        }
    }

    @objc private func handleHide() {
        delegate?.rowDidRequestHide(item)
    }

    @objc private func handleEditNote() {
        delegate?.rowDidRequestEditNote(item)
    }

    @objc private func handleOpenTunnelMenu(_ sender: NSButton) {
        let port = item.primaryPort
        let menu = NSMenu()

        let header = NSMenuItem(
            title: L10n.t("穿透分享端口 :\(port)（零内置，调用本机工具）", "Tunnel port :\(port) (local tools)"),
            action: nil,
            keyEquivalent: ""
        )
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        for tool in installedTunnelTools {
            if tool.hasCLI {
                let runItem = NSMenuItem(
                    title: L10n.t("▶ 在终端运行: \(tool.kind.commandString(port: port))", "▶ Run in Terminal: \(tool.kind.commandString(port: port))"),
                    action: #selector(handleLaunchTunnelMenuItem(_:)),
                    keyEquivalent: ""
                )
                runItem.target = self
                runItem.representedObject = tool
                runItem.tag = Int(port)
                runItem.toolTip = tool.kind.shortTagline
                menu.addItem(runItem)

                let copyItem = NSMenuItem(
                    title: L10n.t("    复制命令 (\(tool.kind.displayName)) — \(tool.kind.shortTagline)", "    Copy cmd (\(tool.kind.displayName)) — \(tool.kind.shortTagline)"),
                    action: #selector(handleCopyTunnelMenuItem(_:)),
                    keyEquivalent: ""
                )
                copyItem.target = self
                copyItem.representedObject = tool
                copyItem.tag = Int(port)
                menu.addItem(copyItem)
            }

            if let appURL = tool.appURL {
                let appItem = NSMenuItem(
                    title: L10n.t("↗ 打开 \(tool.kind.displayName).app", "↗ Open \(tool.kind.displayName).app"),
                    action: #selector(handleOpenAppMenuItem(_:)),
                    keyEquivalent: ""
                )
                appItem.target = self
                appItem.representedObject = appURL
                menu.addItem(appItem)
            }

            menu.addItem(.separator())
        }

        if let last = menu.items.last, last.isSeparatorItem {
            menu.removeItem(last)
        }

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func handleLaunchTunnelMenuItem(_ sender: NSMenuItem) {
        guard let tool = sender.representedObject as? DetectedTunnelTool else { return }
        delegate?.rowDidRequestLaunchTunnel(tool, port: UInt16(sender.tag))
    }

    @objc private func handleCopyTunnelMenuItem(_ sender: NSMenuItem) {
        guard let tool = sender.representedObject as? DetectedTunnelTool else { return }
        let cmd = tool.kind.commandString(port: UInt16(sender.tag))
        delegate?.rowDidRequestCopy(cmd, feedback: L10n.t("已复制 \(cmd)", "Copied \(cmd)"))
    }

    @objc private func handleOpenAppMenuItem(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        delegate?.rowDidRequestOpenURL(url)
    }
}
