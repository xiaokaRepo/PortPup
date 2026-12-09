import AppKit
import Darwin
import Foundation

protocol PopoverViewControllerDelegate: AnyObject {
    func popoverDidRequestQuit()
    func popoverDidRequestClose()
    func popoverDidTogglePinWindow(_ pinned: Bool)
    func popoverDidChangeStatusIconStyle()
    func popoverDidUpdateMetrics(devCount: Int, totalPorts: Int, totalBytes: UInt64)
}

final class PopoverViewController: NSViewController, NSTextFieldDelegate, ProcessRowViewDelegate {
    weak var delegate: PopoverViewControllerDelegate?

    private var snapshot = ScanSnapshot(items: [], scannedAt: Date(), lanIPv4: nil)
    private var installedTunnelTools: [DetectedTunnelTool] = []
    private var searchQuery: String = ""
    private var activeFilter: QuickFilter = .all
    private var expandedPIDs = Set<pid_t>()
    private var collapsedCategories = Set<ProcessCategory>()
    private var isWindowPinned: Bool = false
    private var pendingOptionFocus: Bool = false
    private var awaitingBatchStopConfirm: Bool = false

    private let collapseSystemKey = "PortPup.collapseSystemByDefault"
    private let hiddenSignaturesKey = "PortPup.hiddenSignatures"
    private let pinnedSignaturesKey = "PortPup.pinnedSignatures"

    // Top bar
    private let brandTitleLabel = NSTextField(labelWithString: L10n.appName)
    private var pinWindowButton: GlassCircleButton!
    private var closeWindowButton: GlassCircleButton!

    // Category filter pills & Sort pill
    private let filterBar = NSStackView()
    private var filterButtons: [QuickFilter: GlassFilterPillButton] = [:]
    private var sortButton: GlassFilterPillButton!

    // Hero telemetry deck
    private let overviewTitleLabel = NSTextField(labelWithString: "")
    private let overviewLiveLabel = NSTextField(labelWithString: "")
    private let heroCountLabel = NSTextField(labelWithString: "0")
    private let heroUnitLabel = NSTextField(labelWithString: "")
    private let heroRightSummaryLabel = NSTextField(labelWithString: "")
    private let distributionBar = PortDistributionBarView()
    private let kpiDevTitle = NSTextField(labelWithString: "")
    private let kpiDevValue = NSTextField(labelWithString: "0")
    private let kpiLANTitle = NSTextField(labelWithString: "")
    private let kpiLANValue = NSTextField(labelWithString: "0")
    private let kpiRAMTitle = NSTextField(labelWithString: "")
    private let kpiRAMValue = NSTextField(labelWithString: "0 MB")

    // Right elevated glass card (Network / App RAM / Watchdog chip)
    private let cardNetworkTitle = NSTextField(labelWithString: "")
    private let cardNetworkIP = NSTextField(labelWithString: "127.0.0.1")
    private let cardSelfRAMTitle = NSTextField(labelWithString: "")
    private let cardSelfRAMValue = NSTextField(labelWithString: "—")
    private let cardBottomMetricTitle = NSTextField(labelWithString: "")
    private let cardBottomMetricValue = NSTextField(labelWithString: "0.0%")

    // Search capsule
    private let searchField = NSTextField()
    private let clearSearchButton = NSButton()
    private let searchKeycapLabel = NSTextField(labelWithString: "⌘F")

    // List & Footer
    private let scrollView = NSScrollView()
    private let listStack = NSStackView()
    private let footerStatusLabel = NSTextField(labelWithString: "")
    private let footerRestoreBtn = NSButton()
    private var refreshButton: GlassCircleButton!
    private var settingsButton: GlassCircleButton!

    private let toastLabel = NSTextField(labelWithString: "")
    private var toastHideWorkItem: DispatchWorkItem?
    private var autoRefreshTimer: Timer?
    private var keyMonitor: Any?

    private let scanQueue = DispatchQueue(label: "com.portpup.scanner", qos: .userInitiated)
    private var isScanning = false
    private var scanStartedAt: Date?
    private var scanGeneration: UInt64 = 0
    private var lastListSignature: String = ""

    private var hiddenSignatures: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: hiddenSignaturesKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: hiddenSignaturesKey) }
    }

    private var pinnedSignatures: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: pinnedSignaturesKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: pinnedSignaturesKey) }
    }

    override func loadView() {
        self.view = GlassHUDContainerView(
            frame: NSRect(x: 0, y: 0, width: GlassTheme.panelWidth, height: GlassTheme.panelHeight)
        )
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        if UserDefaults.standard.object(forKey: collapseSystemKey) == nil {
            UserDefaults.standard.set(true, forKey: collapseSystemKey)
        }
        if UserDefaults.standard.bool(forKey: collapseSystemKey) {
            collapsedCategories.insert(.system)
        }

        setupLayout()
        installKeyboardShortcuts()
        performScan()

        // Only poll every 4 seconds WHILE HUD is visible (0% idle CPU when closed)
        autoRefreshTimer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            self?.performScan()
        }
    }

    deinit {
        autoRefreshTimer?.invalidate()
        toastHideWorkItem?.cancel()
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
    }

    // MARK: - Keyboard Shortcuts (⌘F search, ⌘R refresh, Esc clear/close)

    private func installKeyboardShortcuts() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags == .command, let ch = event.charactersIgnoringModifiers?.lowercased() {
                if ch == "f" {
                    self.view.window?.makeFirstResponder(self.searchField)
                    return nil
                }
                if ch == "r" {
                    self.handleManualRefresh()
                    return nil
                }
                if ch == "p" {
                    self.handleTogglePinWindow()
                    return nil
                }
                let filterKeys: [String: QuickFilter] = ["1": .all, "2": .dev, "3": .lan, "4": .apps]
                if let targetFilter = filterKeys[ch] {
                    self.activeFilter = targetFilter
                    self.updateFilterPillStyles()
                    self.rebuildList()
                    return nil
                }
            }
            if event.keyCode == 53 { // Esc
                if !self.searchField.stringValue.isEmpty {
                    self.searchField.stringValue = ""
                    self.searchQuery = ""
                    self.updateSearchChrome()
                    self.rebuildList()
                } else {
                    self.delegate?.popoverDidRequestClose()
                }
                return nil
            }
            return event
        }
    }

    // MARK: - Layout

    private func setupLayout() {
        let topBar = buildTopBar()
        let filterContainer = buildFilterBar()
        let telemetryDeck = buildTelemetryDeck()
        let searchContainer = buildSearchBar()
        let footerView = buildFooter()

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.scrollerStyle = .overlay

        let clipDoc = FlippedView()
        clipDoc.translatesAutoresizingMaskIntoConstraints = false

        listStack.orientation = .vertical
        listStack.alignment = .leading
        listStack.spacing = 4
        listStack.edgeInsets = NSEdgeInsets(top: 4, left: 14, bottom: 12, right: 14)
        listStack.translatesAutoresizingMaskIntoConstraints = false

        clipDoc.addSubview(listStack)
        scrollView.documentView = clipDoc

        NSLayoutConstraint.activate([
            listStack.topAnchor.constraint(equalTo: clipDoc.topAnchor),
            listStack.leadingAnchor.constraint(equalTo: clipDoc.leadingAnchor),
            listStack.trailingAnchor.constraint(equalTo: clipDoc.trailingAnchor),
            listStack.bottomAnchor.constraint(equalTo: clipDoc.bottomAnchor),
            clipDoc.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor)
        ])

        let divider = makeHairline()

        toastLabel.translatesAutoresizingMaskIntoConstraints = false
        toastLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        toastLabel.textColor = .white
        toastLabel.alignment = .center
        toastLabel.wantsLayer = true
        toastLabel.layer?.backgroundColor = NSColor(calibratedWhite: 0.08, alpha: 0.90).cgColor
        toastLabel.layer?.borderWidth = 0.75
        toastLabel.layer?.borderColor = GlassTheme.specularRim.cgColor
        toastLabel.layer?.cornerRadius = 12
        toastLabel.isHidden = true

        view.addSubview(topBar)
        view.addSubview(filterContainer)
        view.addSubview(telemetryDeck)
        view.addSubview(searchContainer)
        view.addSubview(scrollView)
        view.addSubview(divider)
        view.addSubview(footerView)
        view.addSubview(toastLabel)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: view.topAnchor, constant: 14),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            topBar.heightAnchor.constraint(equalToConstant: 28),

            filterContainer.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 12),
            filterContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            filterContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            filterContainer.heightAnchor.constraint(equalToConstant: 28),

            telemetryDeck.topAnchor.constraint(equalTo: filterContainer.bottomAnchor, constant: 14),
            telemetryDeck.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            telemetryDeck.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            searchContainer.topAnchor.constraint(equalTo: telemetryDeck.bottomAnchor, constant: 12),
            searchContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            searchContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            searchContainer.heightAnchor.constraint(equalToConstant: 32),

            scrollView.topAnchor.constraint(equalTo: searchContainer.bottomAnchor, constant: 6),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: divider.topAnchor, constant: -4),

            divider.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            divider.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            divider.bottomAnchor.constraint(equalTo: footerView.topAnchor, constant: -8),

            footerView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            footerView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            footerView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12),
            footerView.heightAnchor.constraint(equalToConstant: 28),

            toastLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toastLabel.bottomAnchor.constraint(equalTo: divider.topAnchor, constant: -10),
            toastLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 130),
            toastLabel.heightAnchor.constraint(equalToConstant: 26)
        ])
    }

    private func buildTopBar() -> NSView {
        let bar = NSView()
        bar.translatesAutoresizingMaskIntoConstraints = false

        // Left frosted brand pill (echoing the top-left capsule in the reference HUD)
        let brandPill = NSView()
        brandPill.translatesAutoresizingMaskIntoConstraints = false
        brandPill.wantsLayer = true
        brandPill.layer?.cornerRadius = 14
        brandPill.layer?.backgroundColor = NSColor(calibratedWhite: 1.0, alpha: 0.085).cgColor
        brandPill.layer?.borderWidth = 0.75
        brandPill.layer?.borderColor = GlassTheme.specularRim.cgColor

        let miniIcon = NSImageView()
        miniIcon.image = PuppyIconRenderer.shared.renderEmblemImage(size: NSSize(width: 18, height: 18), withBackground: true)
        miniIcon.translatesAutoresizingMaskIntoConstraints = false
        miniIcon.wantsLayer = true
        miniIcon.layer?.cornerRadius = 4.5
        miniIcon.layer?.masksToBounds = true

        brandTitleLabel.stringValue = L10n.appName
        brandTitleLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        brandTitleLabel.textColor = GlassTheme.textPrimary
        brandTitleLabel.translatesAutoresizingMaskIntoConstraints = false

        let liveDot = NSView()
        liveDot.translatesAutoresizingMaskIntoConstraints = false
        liveDot.wantsLayer = true
        liveDot.layer?.cornerRadius = 3
        liveDot.layer?.backgroundColor = GlassTheme.accentGreen.cgColor

        brandPill.addSubview(miniIcon)
        brandPill.addSubview(brandTitleLabel)
        brandPill.addSubview(liveDot)

        NSLayoutConstraint.activate([
            brandPill.heightAnchor.constraint(equalToConstant: 28),
            miniIcon.leadingAnchor.constraint(equalTo: brandPill.leadingAnchor, constant: 6),
            miniIcon.centerYAnchor.constraint(equalTo: brandPill.centerYAnchor),
            miniIcon.widthAnchor.constraint(equalToConstant: 18),
            miniIcon.heightAnchor.constraint(equalToConstant: 18),

            brandTitleLabel.leadingAnchor.constraint(equalTo: miniIcon.trailingAnchor, constant: 6),
            brandTitleLabel.centerYAnchor.constraint(equalTo: brandPill.centerYAnchor),

            liveDot.leadingAnchor.constraint(equalTo: brandTitleLabel.trailingAnchor, constant: 6),
            liveDot.trailingAnchor.constraint(equalTo: brandPill.trailingAnchor, constant: -10),
            liveDot.centerYAnchor.constraint(equalTo: brandPill.centerYAnchor),
            liveDot.widthAnchor.constraint(equalToConstant: 6),
            liveDot.heightAnchor.constraint(equalToConstant: 6)
        ])

        pinWindowButton = GlassCircleButton(
            symbolName: "pin",
            tooltip: L10n.tooltipPinWindow,
            target: self,
            action: #selector(handleTogglePinWindow)
        )

        closeWindowButton = GlassCircleButton(
            symbolName: "chevron.up",
            tooltip: L10n.tooltipCloseWindow,
            target: self,
            action: #selector(handleClosePanel)
        )

        bar.addSubview(brandPill)
        bar.addSubview(pinWindowButton)
        bar.addSubview(closeWindowButton)

        NSLayoutConstraint.activate([
            brandPill.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            brandPill.centerYAnchor.constraint(equalTo: bar.centerYAnchor),

            closeWindowButton.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            closeWindowButton.centerYAnchor.constraint(equalTo: bar.centerYAnchor),

            pinWindowButton.trailingAnchor.constraint(equalTo: closeWindowButton.leadingAnchor, constant: -8),
            pinWindowButton.centerYAnchor.constraint(equalTo: bar.centerYAnchor)
        ])

        return bar
    }

    private func buildFilterBar() -> NSView {
        filterBar.orientation = .horizontal
        filterBar.alignment = .centerY
        filterBar.spacing = 7
        filterBar.translatesAutoresizingMaskIntoConstraints = false

        for filter in QuickFilter.allCases {
            let pill = GlassFilterPillButton(
                tag: filter.rawValue,
                symbolName: filterSymbolName(filter),
                target: self,
                action: #selector(handleSelectFilter(_:))
            )
            filterButtons[filter] = pill
            filterBar.addArrangedSubview(pill)
        }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        filterBar.addArrangedSubview(spacer)

        sortButton = GlassFilterPillButton(
            tag: 99,
            symbolName: "arrow.up.arrow.down",
            target: self,
            action: #selector(handleCycleSortMode)
        )
        sortButton.toolTip = L10n.t("切换排序方式（端口 / 内存 / 最新）", "Cycle sort order (Port / RAM / Newest)")
        filterBar.addArrangedSubview(sortButton)

        updateFilterPillStyles()
        return filterBar
    }

    private func filterSymbolName(_ filter: QuickFilter) -> String {
        switch filter {
        case .all: return "square.grid.2x2.fill"
        case .dev: return "chevron.left.forwardslash.chevron.right"
        case .lan: return "wifi"
        case .apps: return "macwindow"
        }
    }

    private func updateFilterPillStyles() {
        let visibleItems = visibleSnapshotItems()
        let devCount = visibleItems.filter { $0.category == .devService }.count
        let lanCount = visibleItems.filter { $0.hasLANExposure }.count
        let appCount = visibleItems.filter { $0.category == .app }.count

        for filter in QuickFilter.allCases {
            guard let pill = filterButtons[filter] else { continue }
            let isSelected = (filter == activeFilter)

            let labelText: String = {
                switch filter {
                case .all: return "\(filter.title) \(visibleItems.count)"
                case .dev: return "\(filter.title) \(devCount)"
                case .lan: return lanCount > 0 ? "\(filter.title) \(lanCount)" : filter.title
                case .apps: return "\(filter.title) \(appCount)"
                }
            }()

            let accent: NSColor? = (filter == .lan && (isSelected || lanCount > 0)) ? GlassTheme.accentAmber : nil
            pill.configure(text: labelText, selected: isSelected, accent: accent)
        }

        let showSort = PortPupSettings.shared.enableSortControl
        sortButton.isHidden = !showSort
        if showSort {
            let mode = PortPupSettings.shared.sortMode
            sortButton.configure(
                text: mode.title,
                selected: mode != .portAsc,
                accent: mode != .portAsc ? GlassTheme.accentTeal : nil
            )
        }
    }

    private func buildTelemetryDeck() -> NSView {
        let deck = NSView()
        deck.translatesAutoresizingMaskIntoConstraints = false

        // Left column: Port Overview + Big Metric + Ratio Bar + 3-column KPIs
        let leftCol = NSView()
        leftCol.translatesAutoresizingMaskIntoConstraints = false

        overviewTitleLabel.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        overviewTitleLabel.textColor = GlassTheme.textPrimary
        overviewTitleLabel.translatesAutoresizingMaskIntoConstraints = false

        overviewLiveLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        overviewLiveLabel.textColor = GlassTheme.textMuted
        overviewLiveLabel.translatesAutoresizingMaskIntoConstraints = false

        heroCountLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 27, weight: .bold)
        heroCountLabel.textColor = GlassTheme.textPrimary
        heroCountLabel.translatesAutoresizingMaskIntoConstraints = false

        heroUnitLabel.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        heroUnitLabel.textColor = GlassTheme.textSecondary
        heroUnitLabel.translatesAutoresizingMaskIntoConstraints = false

        heroRightSummaryLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        heroRightSummaryLabel.textColor = GlassTheme.textSecondary
        heroRightSummaryLabel.alignment = .right
        heroRightSummaryLabel.translatesAutoresizingMaskIntoConstraints = false

        let kpiRow = NSStackView()
        kpiRow.orientation = .horizontal
        kpiRow.distribution = .fillEqually
        kpiRow.alignment = .top
        kpiRow.spacing = 8
        kpiRow.translatesAutoresizingMaskIntoConstraints = false

        func makeKPIColumn(title: NSTextField, value: NSTextField) -> NSStackView {
            title.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
            title.textColor = GlassTheme.textMuted
            title.lineBreakMode = .byTruncatingTail

            value.font = NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .bold)
            value.textColor = GlassTheme.textPrimary
            value.lineBreakMode = .byClipping

            let col = NSStackView(views: [title, value])
            col.orientation = .vertical
            col.alignment = .leading
            col.spacing = 2
            return col
        }

        kpiRow.addArrangedSubview(makeKPIColumn(title: kpiDevTitle, value: kpiDevValue))
        kpiRow.addArrangedSubview(makeKPIColumn(title: kpiLANTitle, value: kpiLANValue))
        kpiRow.addArrangedSubview(makeKPIColumn(title: kpiRAMTitle, value: kpiRAMValue))

        leftCol.addSubview(overviewTitleLabel)
        leftCol.addSubview(overviewLiveLabel)
        leftCol.addSubview(heroCountLabel)
        leftCol.addSubview(heroUnitLabel)
        leftCol.addSubview(heroRightSummaryLabel)
        leftCol.addSubview(distributionBar)
        leftCol.addSubview(kpiRow)

        NSLayoutConstraint.activate([
            overviewTitleLabel.topAnchor.constraint(equalTo: leftCol.topAnchor, constant: 2),
            overviewTitleLabel.leadingAnchor.constraint(equalTo: leftCol.leadingAnchor),

            overviewLiveLabel.centerYAnchor.constraint(equalTo: overviewTitleLabel.centerYAnchor),
            overviewLiveLabel.trailingAnchor.constraint(equalTo: leftCol.trailingAnchor),

            heroCountLabel.topAnchor.constraint(equalTo: overviewTitleLabel.bottomAnchor, constant: 5),
            heroCountLabel.leadingAnchor.constraint(equalTo: leftCol.leadingAnchor),

            heroUnitLabel.firstBaselineAnchor.constraint(equalTo: heroCountLabel.firstBaselineAnchor),
            heroUnitLabel.leadingAnchor.constraint(equalTo: heroCountLabel.trailingAnchor, constant: 6),

            heroRightSummaryLabel.firstBaselineAnchor.constraint(equalTo: heroCountLabel.firstBaselineAnchor),
            heroRightSummaryLabel.trailingAnchor.constraint(equalTo: leftCol.trailingAnchor),

            distributionBar.topAnchor.constraint(equalTo: heroCountLabel.bottomAnchor, constant: 7),
            distributionBar.leadingAnchor.constraint(equalTo: leftCol.leadingAnchor),
            distributionBar.trailingAnchor.constraint(equalTo: leftCol.trailingAnchor),
            distributionBar.heightAnchor.constraint(equalToConstant: 6),

            kpiRow.topAnchor.constraint(equalTo: distributionBar.bottomAnchor, constant: 12),
            kpiRow.leadingAnchor.constraint(equalTo: leftCol.leadingAnchor),
            kpiRow.trailingAnchor.constraint(equalTo: leftCol.trailingAnchor),
            kpiRow.bottomAnchor.constraint(equalTo: leftCol.bottomAnchor, constant: -2)
        ])

        // Right column: Elevated Specular Glass Card (mirrors the Account Pro 100 card)
        let rightCard = GlassCardView(cornerRadius: 15)
        let clickCopyIP = NSClickGestureRecognizer(target: self, action: #selector(handleCopyCardLANIP))
        rightCard.addGestureRecognizer(clickCopyIP)
        rightCard.toolTip = L10n.t("点击复制本机 IP 地址", "Click to copy local IP address")

        cardNetworkTitle.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        cardNetworkTitle.textColor = GlassTheme.textMuted
        cardNetworkTitle.translatesAutoresizingMaskIntoConstraints = false

        cardNetworkIP.font = NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .bold)
        cardNetworkIP.textColor = GlassTheme.textPrimary
        cardNetworkIP.lineBreakMode = .byTruncatingTail
        cardNetworkIP.translatesAutoresizingMaskIntoConstraints = false

        cardSelfRAMTitle.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        cardSelfRAMTitle.textColor = GlassTheme.textMuted
        cardSelfRAMTitle.translatesAutoresizingMaskIntoConstraints = false

        cardSelfRAMValue.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        cardSelfRAMValue.textColor = GlassTheme.textPrimary
        cardSelfRAMValue.alignment = .right
        cardSelfRAMValue.translatesAutoresizingMaskIntoConstraints = false

        // Signature bright luminous chip holding the Watchdog monochrome mark
        let brightChip = NSView()
        brightChip.translatesAutoresizingMaskIntoConstraints = false
        brightChip.wantsLayer = true
        brightChip.layer?.cornerRadius = 8
        brightChip.layer?.cornerCurve = .continuous
        brightChip.layer?.backgroundColor = NSColor(calibratedWhite: 0.93, alpha: 0.94).cgColor

        let chipIcon = NSImageView()
        let dogMark = PuppyIconRenderer.shared.renderMenuBarFrame(
            doorSwing: 0.15,
            pupHopY: 0,
            earWiggleDeg: 0,
            tailWagDeg: 0,
            happyEyes: false,
            colorful: false
        )
        dogMark.isTemplate = true
        chipIcon.image = dogMark
        chipIcon.contentTintColor = NSColor(calibratedWhite: 0.12, alpha: 1.0)
        chipIcon.translatesAutoresizingMaskIntoConstraints = false
        brightChip.addSubview(chipIcon)

        NSLayoutConstraint.activate([
            brightChip.widthAnchor.constraint(equalToConstant: 54),
            brightChip.heightAnchor.constraint(equalToConstant: 28),
            chipIcon.centerXAnchor.constraint(equalTo: brightChip.centerXAnchor),
            chipIcon.centerYAnchor.constraint(equalTo: brightChip.centerYAnchor),
            chipIcon.widthAnchor.constraint(equalToConstant: 22),
            chipIcon.heightAnchor.constraint(equalToConstant: 18)
        ])

        cardBottomMetricTitle.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        cardBottomMetricTitle.textColor = GlassTheme.textMuted
        cardBottomMetricTitle.alignment = .right
        cardBottomMetricTitle.translatesAutoresizingMaskIntoConstraints = false

        cardBottomMetricValue.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .bold)
        cardBottomMetricValue.textColor = GlassTheme.textPrimary
        cardBottomMetricValue.alignment = .right
        cardBottomMetricValue.translatesAutoresizingMaskIntoConstraints = false

        rightCard.addSubview(cardNetworkTitle)
        rightCard.addSubview(cardNetworkIP)
        rightCard.addSubview(cardSelfRAMTitle)
        rightCard.addSubview(cardSelfRAMValue)
        rightCard.addSubview(brightChip)
        rightCard.addSubview(cardBottomMetricTitle)
        rightCard.addSubview(cardBottomMetricValue)

        NSLayoutConstraint.activate([
            cardNetworkTitle.topAnchor.constraint(equalTo: rightCard.topAnchor, constant: 11),
            cardNetworkTitle.leadingAnchor.constraint(equalTo: rightCard.leadingAnchor, constant: 12),

            cardNetworkIP.topAnchor.constraint(equalTo: cardNetworkTitle.bottomAnchor, constant: 2),
            cardNetworkIP.leadingAnchor.constraint(equalTo: rightCard.leadingAnchor, constant: 12),
            cardNetworkIP.trailingAnchor.constraint(equalTo: rightCard.trailingAnchor, constant: -10),

            cardSelfRAMTitle.topAnchor.constraint(equalTo: cardNetworkIP.bottomAnchor, constant: 10),
            cardSelfRAMTitle.leadingAnchor.constraint(equalTo: rightCard.leadingAnchor, constant: 12),

            cardSelfRAMValue.centerYAnchor.constraint(equalTo: cardSelfRAMTitle.centerYAnchor),
            cardSelfRAMValue.trailingAnchor.constraint(equalTo: rightCard.trailingAnchor, constant: -12),

            brightChip.topAnchor.constraint(equalTo: cardSelfRAMTitle.bottomAnchor, constant: 10),
            brightChip.leadingAnchor.constraint(equalTo: rightCard.leadingAnchor, constant: 12),
            brightChip.bottomAnchor.constraint(equalTo: rightCard.bottomAnchor, constant: -11),

            cardBottomMetricTitle.topAnchor.constraint(equalTo: brightChip.topAnchor, constant: 1),
            cardBottomMetricTitle.trailingAnchor.constraint(equalTo: rightCard.trailingAnchor, constant: -12),

            cardBottomMetricValue.bottomAnchor.constraint(equalTo: brightChip.bottomAnchor, constant: -1),
            cardBottomMetricValue.trailingAnchor.constraint(equalTo: rightCard.trailingAnchor, constant: -12)
        ])

        deck.addSubview(leftCol)
        deck.addSubview(rightCard)

        NSLayoutConstraint.activate([
            rightCard.topAnchor.constraint(equalTo: deck.topAnchor),
            rightCard.trailingAnchor.constraint(equalTo: deck.trailingAnchor),
            rightCard.bottomAnchor.constraint(equalTo: deck.bottomAnchor),
            rightCard.widthAnchor.constraint(equalToConstant: 164),

            leftCol.topAnchor.constraint(equalTo: deck.topAnchor),
            leftCol.leadingAnchor.constraint(equalTo: deck.leadingAnchor),
            leftCol.trailingAnchor.constraint(equalTo: rightCard.leadingAnchor, constant: -16),
            leftCol.bottomAnchor.constraint(equalTo: deck.bottomAnchor)
        ])

        return deck
    }

    private func buildSearchBar() -> NSView {
        let box = NSView()
        box.translatesAutoresizingMaskIntoConstraints = false
        box.wantsLayer = true
        box.layer?.cornerRadius = 10
        box.layer?.cornerCurve = .continuous
        box.layer?.backgroundColor = GlassTheme.glassFillSubtle.cgColor
        box.layer?.borderWidth = 0.75
        box.layer?.borderColor = GlassTheme.hairline.cgColor

        let mag = NSImageView()
        mag.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        mag.contentTintColor = GlassTheme.textMuted
        mag.translatesAutoresizingMaskIntoConstraints = false

        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.isBordered = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.font = NSFont.systemFont(ofSize: 12.5)
        searchField.textColor = GlassTheme.textPrimary
        searchField.delegate = self

        clearSearchButton.translatesAutoresizingMaskIntoConstraints = false
        clearSearchButton.isBordered = false
        clearSearchButton.bezelStyle = .inline
        clearSearchButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: nil)
        clearSearchButton.contentTintColor = GlassTheme.textMuted
        clearSearchButton.target = self
        clearSearchButton.action = #selector(handleClearSearch)
        clearSearchButton.isHidden = true

        searchKeycapLabel.translatesAutoresizingMaskIntoConstraints = false
        searchKeycapLabel.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .medium)
        searchKeycapLabel.textColor = GlassTheme.textMuted
        searchKeycapLabel.alignment = .center
        searchKeycapLabel.wantsLayer = true
        searchKeycapLabel.layer?.cornerRadius = 4
        searchKeycapLabel.layer?.backgroundColor = NSColor(calibratedWhite: 1.0, alpha: 0.06).cgColor

        box.addSubview(mag)
        box.addSubview(searchField)
        box.addSubview(clearSearchButton)
        box.addSubview(searchKeycapLabel)

        NSLayoutConstraint.activate([
            mag.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 10),
            mag.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            mag.widthAnchor.constraint(equalToConstant: 13),
            mag.heightAnchor.constraint(equalToConstant: 13),

            searchField.leadingAnchor.constraint(equalTo: mag.trailingAnchor, constant: 7),
            searchField.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            searchField.trailingAnchor.constraint(equalTo: clearSearchButton.leadingAnchor, constant: -4),

            clearSearchButton.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -8),
            clearSearchButton.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            clearSearchButton.widthAnchor.constraint(equalToConstant: 16),
            clearSearchButton.heightAnchor.constraint(equalToConstant: 16),

            searchKeycapLabel.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -8),
            searchKeycapLabel.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            searchKeycapLabel.widthAnchor.constraint(equalToConstant: 24),
            searchKeycapLabel.heightAnchor.constraint(equalToConstant: 17)
        ])

        updateSearchPlaceholder()
        return box
    }

    private func updateSearchPlaceholder() {
        searchField.placeholderAttributedString = NSAttributedString(
            string: L10n.searchPlaceholder,
            attributes: [
                .font: NSFont.systemFont(ofSize: 12),
                .foregroundColor: GlassTheme.textMuted
            ]
        )
    }

    private func updateSearchChrome() {
        let hasText = !searchField.stringValue.isEmpty
        clearSearchButton.isHidden = !hasText
        searchKeycapLabel.isHidden = hasText
    }

    private func buildFooter() -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false

        footerStatusLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        footerStatusLabel.textColor = GlassTheme.textMuted
        footerStatusLabel.translatesAutoresizingMaskIntoConstraints = false

        footerRestoreBtn.translatesAutoresizingMaskIntoConstraints = false
        footerRestoreBtn.isBordered = false
        footerRestoreBtn.bezelStyle = .inline
        footerRestoreBtn.wantsLayer = true
        footerRestoreBtn.layer?.cornerRadius = 10
        footerRestoreBtn.layer?.backgroundColor = GlassTheme.glassFillSubtle.cgColor
        footerRestoreBtn.layer?.borderWidth = 0.75
        footerRestoreBtn.layer?.borderColor = GlassTheme.hairline.cgColor
        footerRestoreBtn.target = self
        footerRestoreBtn.action = #selector(handleRestoreHidden)
        footerRestoreBtn.isHidden = true

        refreshButton = GlassCircleButton(
            symbolName: "arrow.clockwise",
            tooltip: L10n.tooltipRefresh,
            target: self,
            action: #selector(handleManualRefresh)
        )

        settingsButton = GlassCircleButton(
            symbolName: "gearshape",
            tooltip: L10n.tooltipSettings,
            target: self,
            action: #selector(handleOpenSettings(_:))
        )

        container.addSubview(footerStatusLabel)
        container.addSubview(footerRestoreBtn)
        container.addSubview(refreshButton)
        container.addSubview(settingsButton)

        NSLayoutConstraint.activate([
            footerStatusLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            footerStatusLabel.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            footerRestoreBtn.leadingAnchor.constraint(equalTo: footerStatusLabel.trailingAnchor, constant: 8),
            footerRestoreBtn.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            footerRestoreBtn.heightAnchor.constraint(equalToConstant: 20),

            settingsButton.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            settingsButton.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            refreshButton.trailingAnchor.constraint(equalTo: settingsButton.leadingAnchor, constant: -8),
            refreshButton.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])
        return container
    }

    private func makeHairline() -> NSView {
        let line = NSView()
        line.translatesAutoresizingMaskIntoConstraints = false
        line.wantsLayer = true
        line.layer?.backgroundColor = GlassTheme.hairline.cgColor
        line.heightAnchor.constraint(equalToConstant: 0.75).isActive = true
        return line
    }

    // MARK: - Scanning & Rendering

    func performScan(force: Bool = false) {
        if isScanning {
            // Never permanently jam refreshes if an earlier background scan took >5s
            let elapsed = scanStartedAt.map { Date().timeIntervalSince($0) } ?? 0
            guard force || elapsed > 5.0 else { return }
        }
        isScanning = true
        scanStartedAt = Date()
        scanGeneration &+= 1
        let expectedGen = scanGeneration

        scanQueue.async { [weak self] in
            let newSnapshot: ScanSnapshot = autoreleasepool {
                let raw = LibProcScanner.shared.scanListeningProcesses()
                let lanIP = LibProcScanner.shared.localLANIPv4()
                let dockerPortMap = DockerSocketMapper.shared.fetchPortMappings()
                let resolved = raw.map { ServiceResolver.shared.resolve($0, dockerPortMap: dockerPortMap) }
                    .sorted { lhs, rhs in
                        if lhs.category != rhs.category { return lhs.category < rhs.category }
                        if lhs.primaryPort != rhs.primaryPort { return lhs.primaryPort < rhs.primaryPort }
                        return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
                    }
                return ScanSnapshot(items: resolved, scannedAt: Date(), lanIPv4: lanIP)
            }
            let detectedTools = TunnelServiceHelper.shared.detectInstalledTools(forceRefresh: force)

            DispatchQueue.main.async {
                guard let self else { return }
                // Drop stale scan results if a newer manual scan was already issued
                guard expectedGen == self.scanGeneration else { return }
                self.isScanning = false
                self.scanStartedAt = nil
                self.snapshot = newSnapshot
                self.installedTunnelTools = detectedTools

                let visible = self.visibleSnapshotItems()
                let totalPorts = visible.reduce(0) { $0 + $1.uniquePorts.count }
                let totalBytes = visible.reduce(UInt64(0)) { $0 + $1.residentMemoryBytes }
                self.delegate?.popoverDidUpdateMetrics(
                    devCount: newSnapshot.devCount,
                    totalPorts: totalPorts,
                    totalBytes: totalBytes
                )

                if self.pendingOptionFocus {
                    self.pendingOptionFocus = false
                    self.applyOptionFocus()
                } else {
                    self.refreshUI()
                }
            }
        }
    }

    func requestOptionFocusOnNextScan() {
        pendingOptionFocus = true
    }

    func triggerOptionFocus() {
        if snapshot.items.isEmpty {
            pendingOptionFocus = true
        } else {
            applyOptionFocus()
        }
    }

    private func applyOptionFocus() {
        let items = visibleSnapshotItems().filter { !$0.isSystemProtected }
        let target: ResolvedProcessItem? = items
            .filter { $0.isRecentlyStarted }
            .sorted { ($0.startTime ?? .distantPast) > ($1.startTime ?? .distantPast) }
            .first
            ?? items.max(by: { $0.residentMemoryBytes < $1.residentMemoryBytes })

        if let target {
            PortPupSettings.shared.sortMode = target.isRecentlyStarted ? .newestFirst : .memoryDesc
            expandedPIDs.insert(target.pid)
            activeFilter = target.category == .devService ? .dev : .all
            lastListSignature = ""
            refreshUI()
            showToast(L10n.t("⌥ 快捷聚焦: \(target.displayName)", "⌥ Focused: \(target.displayName)"))
        } else {
            refreshUI()
        }
    }

    private func refreshUI() {
        brandTitleLabel.stringValue = L10n.appName
        updateSearchPlaceholder()
        updateSearchChrome()
        refreshButton.toolTip = L10n.tooltipRefresh
        settingsButton.toolTip = L10n.tooltipSettings
        pinWindowButton.toolTip = isWindowPinned ? L10n.tooltipUnpinWindow : L10n.tooltipPinWindow
        closeWindowButton.toolTip = L10n.tooltipCloseWindow
        updateTelemetryAndFooter()
        updateFilterPillStyles()
        rebuildList()
    }

    private func visibleSnapshotItems() -> [ResolvedProcessItem] {
        let hidden = hiddenSignatures
        if hidden.isEmpty { return snapshot.items }
        return snapshot.items.filter { !hidden.contains($0.hideSignature) }
    }

    private func updateTelemetryAndFooter() {
        let visible = visibleSnapshotItems()
        let devCount = visible.filter { $0.category == .devService }.count
        let appCount = visible.filter { $0.category == .app }.count
        let totalPorts = visible.reduce(0) { $0 + $1.uniquePorts.count }
        let lanPorts = visible.reduce(0) { acc, item in
            acc + Set(item.endpoints.filter { $0.isLANExposed }.map { $0.port }).count
        }
        let totalBytes = visible.reduce(UInt64(0)) { $0 + $1.residentMemoryBytes }

        overviewTitleLabel.stringValue = L10n.hudOverviewTitle
        overviewLiveLabel.stringValue = L10n.hudLiveKernel
        heroCountLabel.stringValue = "\(totalPorts)"
        heroUnitLabel.stringValue = L10n.hudListeningUnit

        if lanPorts > 0 {
            heroRightSummaryLabel.stringValue = L10n.summaryLAN(lanPorts)
            heroRightSummaryLabel.textColor = GlassTheme.accentAmber
        } else {
            heroRightSummaryLabel.stringValue = L10n.t("\(visible.count) 个进程", "\(visible.count) procs")
            heroRightSummaryLabel.textColor = GlassTheme.textSecondary
        }

        distributionBar.update(lan: lanPorts, dev: devCount, app: appCount, total: max(visible.count, 1))

        kpiDevTitle.stringValue = L10n.hudMetricDev
        kpiDevValue.stringValue = "\(devCount)"

        kpiLANTitle.stringValue = L10n.hudMetricLAN
        kpiLANValue.stringValue = "\(lanPorts)"
        kpiLANValue.textColor = lanPorts > 0 ? GlassTheme.accentAmber : GlassTheme.textPrimary

        kpiRAMTitle.stringValue = L10n.hudMetricTotalRAM
        kpiRAMValue.stringValue = formatBytesCompact(totalBytes)

        // Right elevated glass card
        cardNetworkTitle.stringValue = L10n.hudCardNetwork
        cardNetworkIP.stringValue = snapshot.lanIPv4 ?? "127.0.0.1"
        cardSelfRAMTitle.stringValue = L10n.hudCardSelfRAM
        cardSelfRAMValue.stringValue = formattedSelfMemory()

        if !installedTunnelTools.isEmpty {
            cardBottomMetricTitle.stringValue = L10n.hudCardTunnels
            cardBottomMetricValue.stringValue = L10n.hudTunnelsReady(installedTunnelTools.count)
            cardBottomMetricValue.textColor = GlassTheme.accentTeal
        } else {
            cardBottomMetricTitle.stringValue = L10n.hudCardIdleCPU
            cardBottomMetricValue.stringValue = "0.0%"
            cardBottomMetricValue.textColor = GlassTheme.textPrimary
        }

        // Bottom footer
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        footerStatusLabel.stringValue = L10n.footerUpdated(formatter.string(from: snapshot.scannedAt))

        let hiddenCount = hiddenSignatures.count
        if hiddenCount > 0 {
            footerRestoreBtn.isHidden = false
            footerRestoreBtn.attributedTitle = NSAttributedString(
                string: L10n.t("  恢复隐藏 (\(hiddenCount))  ", "  Restore (\(hiddenCount))  "),
                attributes: [
                    .font: NSFont.systemFont(ofSize: 10.5, weight: .medium),
                    .foregroundColor: GlassTheme.textSecondary
                ]
            )
        } else {
            footerRestoreBtn.isHidden = true
        }
    }

    private func formatBytesCompact(_ bytes: UInt64) -> String {
        let mb = Double(bytes) / (1024.0 * 1024.0)
        if mb >= 1024.0 {
            return String(format: "%.1f GB", mb / 1024.0)
        }
        return String(format: "%.0f MB", mb)
    }

    private func formattedSelfMemory() -> String {
        var rusage = rusage_info_v4()
        let ret = withUnsafeMutablePointer(to: &rusage) { ptr in
            proc_pid_rusage(getpid(), RUSAGE_INFO_V4, UnsafeMutableRawPointer(ptr).assumingMemoryBound(to: rusage_info_t?.self))
        }
        if ret == 0 && rusage.ri_phys_footprint > 0 {
            let mb = Double(rusage.ri_phys_footprint) / (1024.0 * 1024.0)
            return String(format: "%.1f MB", mb)
        }
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.stride)
        let res = proc_pidinfo(getpid(), PROC_PIDTASKINFO, 0, &info, size)
        if res == size {
            let mb = Double(info.pti_resident_size) / (1024.0 * 1024.0)
            return String(format: "%.1f MB", mb)
        }
        return "—"
    }

    private func rebuildList(force: Bool = false) {
        let visibleItems = visibleSnapshotItems()
        let filteredByTab: [ResolvedProcessItem] = {
            switch activeFilter {
            case .all: return visibleItems
            case .dev: return visibleItems.filter { $0.category == .devService }
            case .lan: return visibleItems.filter { $0.hasLANExposure }
            case .apps: return visibleItems.filter { $0.category == .app }
            }
        }()

        let filtered = filteredByTab.filter { $0.matches(query: searchQuery) }

        let renderSignature = computeListRenderSignature(items: filtered)
        if !force && renderSignature == lastListSignature && !listStack.arrangedSubviews.isEmpty {
            return
        }
        lastListSignature = renderSignature

        let savedScrollOrigin = scrollView.contentView.bounds.origin

        for sub in listStack.arrangedSubviews {
            listStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }

        if filtered.isEmpty {
            let emptyText: String
            if visibleItems.isEmpty {
                emptyText = L10n.emptyNoPorts
            } else if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                emptyText = L10n.emptyNoMatches(searchQuery)
            } else {
                emptyText = L10n.emptyFilter
            }
            let emptyLabel = NSTextField(labelWithString: emptyText)
            emptyLabel.font = NSFont.systemFont(ofSize: 12.5)
            emptyLabel.textColor = GlassTheme.textMuted
            emptyLabel.alignment = .center
            emptyLabel.translatesAutoresizingMaskIntoConstraints = false
            let box = NSView()
            box.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(emptyLabel)
            NSLayoutConstraint.activate([
                box.heightAnchor.constraint(equalToConstant: 120),
                emptyLabel.centerXAnchor.constraint(equalTo: box.centerXAnchor),
                emptyLabel.centerYAnchor.constraint(equalTo: box.centerYAnchor)
            ])
            listStack.addArrangedSubview(box)
            box.widthAnchor.constraint(equalTo: listStack.widthAnchor, constant: -28).isActive = true
            return
        }

        let forceExpand = !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || activeFilter != .all
        let pinned = pinnedSignatures
        let sortMode = PortPupSettings.shared.sortMode

        for category in ProcessCategory.allCases {
            let groupItems = filtered
                .filter { $0.category == category }
                .sorted { lhs, rhs in
                    let lp = pinned.contains(lhs.pinSignature)
                    let rp = pinned.contains(rhs.pinSignature)
                    if lp != rp { return lp && !rp }
                    switch sortMode {
                    case .portAsc:
                        if lhs.primaryPort != rhs.primaryPort { return lhs.primaryPort < rhs.primaryPort }
                    case .memoryDesc:
                        if lhs.residentMemoryBytes != rhs.residentMemoryBytes { return lhs.residentMemoryBytes > rhs.residentMemoryBytes }
                    case .newestFirst:
                        let ls = lhs.startTime ?? .distantPast
                        let rs = rhs.startTime ?? .distantPast
                        if ls != rs { return ls > rs }
                    }
                    return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
                }
            guard !groupItems.isEmpty else { continue }

            let isCollapsed = !forceExpand && collapsedCategories.contains(category)
            let stoppableDevCount = (category == .devService)
                ? groupItems.filter { !$0.isSystemProtected && !pinned.contains($0.pinSignature) }.count
                : 0
            let sectionHeader = buildSectionHeader(
                category: category,
                count: groupItems.count,
                isCollapsed: isCollapsed,
                stoppableDevCount: stoppableDevCount
            )
            listStack.addArrangedSubview(sectionHeader)
            sectionHeader.widthAnchor.constraint(equalTo: listStack.widthAnchor, constant: -28).isActive = true

            if !isCollapsed {
                for item in groupItems {
                    let row = ProcessRowView(
                        item: item,
                        isExpanded: expandedPIDs.contains(item.pid),
                        isPinned: pinned.contains(item.pinSignature),
                        lanIPv4: snapshot.lanIPv4,
                        installedTunnelTools: installedTunnelTools,
                        delegate: self
                    )
                    listStack.addArrangedSubview(row)
                    row.widthAnchor.constraint(equalTo: listStack.widthAnchor, constant: -28).isActive = true
                }
            }
        }

        view.layoutSubtreeIfNeeded()
        scrollView.contentView.scroll(to: savedScrollOrigin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func computeListRenderSignature(items: [ResolvedProcessItem]) -> String {
        let s = PortPupSettings.shared
        var parts: [String] = [
            L10n.isZH ? "zh" : "en",
            "\(activeFilter.rawValue)",
            "\(s.sortMode.rawValue)",
            "\(s.showActiveConnections)",
            "\(s.enableCustomNotes)",
            "\(s.enableBatchStopDev)",
            awaitingBatchStopConfirm ? "1" : "0",
            searchQuery,
            snapshot.lanIPv4 ?? "",
            installedTunnelTools.map { $0.kind.rawValue }.joined(separator: ","),
            collapsedCategories.map { "\($0.rawValue)" }.sorted().joined(separator: ","),
            pinnedSignatures.sorted().joined(separator: ";")
        ]
        for item in items {
            let ports = item.endpoints.map { "\($0.address):\($0.port)" }.joined(separator: ",")
            let exp = expandedPIDs.contains(item.pid) ? "1" : "0"
            let note = s.note(for: item.pinSignature) ?? ""
            let docker = item.dockerBindings.map { $0.containerName }.joined(separator: ",")
            parts.append("\(item.pid)|\(item.displayName)|\(item.formattedMemory)|\(item.totalActiveConnections)|\(exp)|\(note)|\(docker)|\(ports)")
        }
        return parts.joined(separator: "\n")
    }

    private func buildSectionHeader(category: ProcessCategory, count: Int, isCollapsed: Bool, stoppableDevCount: Int) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false

        let btn = NSButton()
        btn.isBordered = false
        btn.title = ""
        btn.tag = category.rawValue
        btn.target = self
        btn.action = #selector(handleToggleSection(_:))
        btn.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: category.title)
        label.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        label.textColor = GlassTheme.textMuted
        label.translatesAutoresizingMaskIntoConstraints = false

        let countLabel = NSTextField(labelWithString: "\(count)  \(isCollapsed ? "›" : "⌄")")
        countLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        countLabel.textColor = GlassTheme.textMuted
        countLabel.translatesAutoresizingMaskIntoConstraints = false

        let line = NSView()
        line.translatesAutoresizingMaskIntoConstraints = false
        line.wantsLayer = true
        line.layer?.backgroundColor = GlassTheme.hairline.cgColor

        btn.addSubview(label)
        btn.addSubview(line)
        btn.addSubview(countLabel)

        container.addSubview(btn)

        let showBatchStop = (category == .devService)
            && PortPupSettings.shared.enableBatchStopDev
            && stoppableDevCount >= 2

        if showBatchStop {
            let batchBtn = GlassActionPillButton(
                title: awaitingBatchStopConfirm
                    ? L10n.t("确认停 \(stoppableDevCount)?", "Confirm \(stoppableDevCount)?")
                    : L10n.t("停 Dev", "Stop Dev"),
                symbolName: "stop.circle",
                tint: awaitingBatchStopConfirm ? .white : GlassTheme.accentCoral,
                target: self,
                action: #selector(handleBatchStopDev)
            )
            if awaitingBatchStopConfirm {
                batchBtn.setArmed(true, title: L10n.t("确认停 \(stoppableDevCount)?", "Confirm \(stoppableDevCount)?"))
            }
            batchBtn.toolTip = L10n.t("优雅停止所有未置顶的开发服务 (SIGTERM)", "Stop all unpinned dev services (SIGTERM)")
            container.addSubview(batchBtn)

            NSLayoutConstraint.activate([
                container.heightAnchor.constraint(equalToConstant: 24),
                batchBtn.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -2),
                batchBtn.centerYAnchor.constraint(equalTo: container.centerYAnchor),

                btn.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                btn.trailingAnchor.constraint(equalTo: batchBtn.leadingAnchor, constant: -6),
                btn.topAnchor.constraint(equalTo: container.topAnchor),
                btn.bottomAnchor.constraint(equalTo: container.bottomAnchor)
            ])
        } else {
            NSLayoutConstraint.activate([
                container.heightAnchor.constraint(equalToConstant: 22),
                btn.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                btn.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                btn.topAnchor.constraint(equalTo: container.topAnchor),
                btn.bottomAnchor.constraint(equalTo: container.bottomAnchor)
            ])
        }

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: btn.leadingAnchor, constant: 4),
            label.centerYAnchor.constraint(equalTo: btn.centerYAnchor),

            line.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 8),
            line.trailingAnchor.constraint(equalTo: countLabel.leadingAnchor, constant: -8),
            line.centerYAnchor.constraint(equalTo: btn.centerYAnchor),
            line.heightAnchor.constraint(equalToConstant: 0.75),

            countLabel.trailingAnchor.constraint(equalTo: btn.trailingAnchor, constant: -4),
            countLabel.centerYAnchor.constraint(equalTo: btn.centerYAnchor)
        ])

        return container
    }

    // MARK: - NSTextFieldDelegate (Search)

    func controlTextDidChange(_ obj: Notification) {
        searchQuery = searchField.stringValue
        updateSearchChrome()
        rebuildList()
    }

    @objc private func handleClearSearch() {
        searchField.stringValue = ""
        searchQuery = ""
        updateSearchChrome()
        rebuildList()
    }

    @objc private func handleSelectFilter(_ sender: NSControl) {
        guard let filter = QuickFilter(rawValue: sender.tag) else { return }
        activeFilter = filter
        updateFilterPillStyles()
        rebuildList()
    }

    @objc private func handleTogglePinWindow() {
        isWindowPinned.toggle()
        pinWindowButton.isToggledOn = isWindowPinned
        pinWindowButton.image = NSImage(
            systemSymbolName: isWindowPinned ? "pin.fill" : "pin",
            accessibilityDescription: isWindowPinned ? L10n.tooltipUnpinWindow : L10n.tooltipPinWindow
        )
        pinWindowButton.toolTip = isWindowPinned ? L10n.tooltipUnpinWindow : L10n.tooltipPinWindow
        delegate?.popoverDidTogglePinWindow(isWindowPinned)
        showToast(isWindowPinned ? L10n.t("已固定悬浮窗置顶", "HUD pinned on top") : L10n.t("已恢复自动收起", "HUD auto-hide restored"))
    }

    @objc private func handleClosePanel() {
        delegate?.popoverDidRequestClose()
    }

    @objc private func handleCopyCardLANIP() {
        let ip = snapshot.lanIPv4 ?? "127.0.0.1"
        rowDidRequestCopy(ip, feedback: L10n.t("已复制本机 IP \(ip)", "Copied local IP \(ip)"))
    }

    @objc private func handleManualRefresh() {
        performScan(force: true)
        showToast(L10n.toastRefreshed)
    }

    @objc private func handleToggleSection(_ sender: NSButton) {
        guard let category = ProcessCategory(rawValue: sender.tag) else { return }
        if collapsedCategories.contains(category) {
            collapsedCategories.remove(category)
        } else {
            collapsedCategories.insert(category)
        }
        rebuildList()
    }

    @objc private func handleOpenSettings(_ sender: NSButton) {
        let menu = NSMenu()

        let launchItem = NSMenuItem(title: L10n.menuLaunchAtLogin, action: #selector(handleToggleLaunchAtLogin), keyEquivalent: "")
        launchItem.target = self
        launchItem.state = LaunchAtLoginManager.shared.isEnabled ? .on : .off
        menu.addItem(launchItem)

        let collapseSysItem = NSMenuItem(title: L10n.menuCollapseSystem, action: #selector(handleToggleCollapseSystem), keyEquivalent: "")
        collapseSysItem.target = self
        collapseSysItem.state = UserDefaults.standard.bool(forKey: collapseSystemKey) ? .on : .off
        menu.addItem(collapseSysItem)

        let colorIconItem = NSMenuItem(title: L10n.menuColorfulIcon, action: #selector(handleToggleColorfulIcon), keyEquivalent: "")
        colorIconItem.target = self
        colorIconItem.state = PuppyIconRenderer.shared.isColorfulMenuBarEnabled ? .on : .off
        menu.addItem(colorIconItem)

        // Menu bar badge stats submenu
        let badgeParent = NSMenuItem(title: L10n.menuShowPortCount, action: nil, keyEquivalent: "")
        let badgeMenu = NSMenu()
        let currentBadgeMode = PortPupSettings.shared.menuBarBadgeMode
        for mode in MenuBarBadgeMode.allCases {
            let item = NSMenuItem(title: mode.title, action: #selector(handleSelectBadgeMode(_:)), keyEquivalent: "")
            item.target = self
            item.tag = mode.rawValue
            item.state = (mode == currentBadgeMode) ? .on : .off
            badgeMenu.addItem(item)
        }
        badgeParent.submenu = badgeMenu
        menu.addItem(badgeParent)

        // Sort mode submenu
        let sortParent = NSMenuItem(title: L10n.menuSortMode, action: nil, keyEquivalent: "")
        let sortMenu = NSMenu()
        let currentSort = PortPupSettings.shared.sortMode
        for mode in PortSortMode.allCases {
            let item = NSMenuItem(title: mode.menuTitle, action: #selector(handleSelectSortMode(_:)), keyEquivalent: "")
            item.target = self
            item.tag = mode.rawValue
            item.state = (mode == currentSort) ? .on : .off
            sortMenu.addItem(item)
        }
        sortParent.submenu = sortMenu
        menu.addItem(sortParent)

        // On-demand feature toggles submenu ("按需开启")
        let featParent = NSMenuItem(title: L10n.menuEnhancements, action: nil, keyEquivalent: "")
        let featMenu = NSMenu()
        let s = PortPupSettings.shared
        let featureRows: [(String, Bool, Selector)] = [
            (L10n.t("Docker / OrbStack 容器映射", "Docker / OrbStack Container Mapping"), s.enableDockerMapping, #selector(handleToggleDockerMapping)),
            (L10n.t("显示活跃连接数 (conn)", "Active TCP Connections (conn)"), s.showActiveConnections, #selector(handleToggleActiveConns)),
            (L10n.t("筛选栏显示排序切换按钮", "Sort Pill in Filter Bar"), s.enableSortControl, #selector(handleToggleSortControl)),
            (L10n.t("批量停止开发服务 (停 Dev)", "Batch Stop Dev Services"), s.enableBatchStopDev, #selector(handleToggleBatchStop)),
            (L10n.t("端口自定义备注 (Note)", "Custom Service Notes"), s.enableCustomNotes, #selector(handleToggleCustomNotes)),
            (L10n.t("⌥+点击图标聚焦最新/高内存", "Option+Click Menu Bar Focus"), s.enableOptionClickFocus, #selector(handleToggleOptionFocus))
        ]
        for (title, enabled, sel) in featureRows {
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            item.target = self
            item.state = enabled ? .on : .off
            featMenu.addItem(item)
        }
        featParent.submenu = featMenu
        menu.addItem(featParent)

        // Language submenu
        let langParent = NSMenuItem(title: L10n.menuLanguage, action: nil, keyEquivalent: "")
        let langMenu = NSMenu()
        let langs: [(AppLanguage, String)] = [
            (.system, L10n.menuLangAuto),
            (.zhHans, "简体中文"),
            (.english, "English")
        ]
        for (lang, title) in langs {
            let item = NSMenuItem(title: title, action: #selector(handleSelectLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = lang.rawValue
            item.state = (AppLanguage.current == lang) ? .on : .off
            langMenu.addItem(item)
        }
        langParent.submenu = langMenu
        menu.addItem(langParent)

        // Zero-bloat external tunnel tools status & quick hints
        let tunnelParent = NSMenuItem(title: L10n.menuTunnelTools, action: nil, keyEquivalent: "")
        let tunnelSubmenu = NSMenu()
        let detectedTools = TunnelServiceHelper.shared.detectInstalledTools(forceRefresh: true)
        if detectedTools.isEmpty {
            let noneHint = NSMenuItem(
                title: L10n.t("未检测到 tailcat / cloudflared / tailscale", "No local tunnel CLI detected"),
                action: nil,
                keyEquivalent: ""
            )
            noneHint.isEnabled = false
            tunnelSubmenu.addItem(noneHint)

            let whyHint = NSMenuItem(
                title: L10n.t("不内置二进制，安装后展开端口自动显示快捷入口", "Zero-bloat: install any CLI to unlock row tunnel actions"),
                action: nil,
                keyEquivalent: ""
            )
            whyHint.isEnabled = false
            tunnelSubmenu.addItem(whyHint)
            tunnelSubmenu.addItem(.separator())

            for kind in [TunnelToolKind.tailcat, .cloudflared] {
                let copyInstall = NSMenuItem(
                    title: L10n.t("复制安装命令: \(kind.installCommand)", "Copy install: \(kind.installCommand)"),
                    action: #selector(handleCopyTunnelInstall(_:)),
                    keyEquivalent: ""
                )
                copyInstall.target = self
                copyInstall.representedObject = kind.installCommand
                tunnelSubmenu.addItem(copyInstall)

                let docsItem = NSMenuItem(
                    title: L10n.t("↗ 了解 \(kind.displayName) (\(kind.shortTagline))", "↗ About \(kind.displayName) (\(kind.shortTagline))"),
                    action: #selector(handleOpenExternalURL(_:)),
                    keyEquivalent: ""
                )
                docsItem.target = self
                docsItem.representedObject = kind.docsURL
                tunnelSubmenu.addItem(docsItem)
            }
        } else {
            for tool in detectedTools {
                let pathDesc = tool.executablePath ?? tool.appURL?.path ?? ""
                let foundItem = NSMenuItem(
                    title: "✓ \(tool.kind.displayName) — \(tool.kind.shortTagline)",
                    action: #selector(handleOpenExternalURL(_:)),
                    keyEquivalent: ""
                )
                foundItem.target = self
                foundItem.representedObject = tool.appURL ?? tool.kind.docsURL
                foundItem.toolTip = pathDesc
                tunnelSubmenu.addItem(foundItem)
            }
            tunnelSubmenu.addItem(.separator())
            let tipItem = NSMenuItem(
                title: L10n.t("展开任意端口卡片即可一键在终端启动穿透", "Expand any port row to launch tunnel in Terminal"),
                action: nil,
                keyEquivalent: ""
            )
            tipItem.isEnabled = false
            tunnelSubmenu.addItem(tipItem)
        }
        tunnelParent.submenu = tunnelSubmenu
        menu.addItem(tunnelParent)

        let hiddenCount = hiddenSignatures.count
        if hiddenCount > 0 {
            menu.addItem(.separator())
            let restoreItem = NSMenuItem(
                title: "\(L10n.menuRestoreHidden) (\(hiddenCount))",
                action: #selector(handleRestoreHidden),
                keyEquivalent: ""
            )
            restoreItem.target = self
            menu.addItem(restoreItem)
        }

        menu.addItem(.separator())

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.3.0"
        let aboutItem = NSMenuItem(title: "\(L10n.appName) (PortPup) v\(version)", action: nil, keyEquivalent: "")
        aboutItem.isEnabled = false
        menu.addItem(aboutItem)

        let quitItem = NSMenuItem(title: L10n.menuQuit, action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 6), in: sender)
    }

    @objc private func handleToggleLaunchAtLogin() {
        let nextState = !LaunchAtLoginManager.shared.isEnabled
        let ok = LaunchAtLoginManager.shared.setEnabled(nextState)
        if ok {
            showToast(nextState ? L10n.toastLaunchOn : L10n.toastLaunchOff)
        } else {
            showToast(L10n.toastLaunchFail)
        }
    }

    @objc private func handleToggleCollapseSystem() {
        let next = !UserDefaults.standard.bool(forKey: collapseSystemKey)
        UserDefaults.standard.set(next, forKey: collapseSystemKey)
        if next {
            collapsedCategories.insert(.system)
        } else {
            collapsedCategories.remove(.system)
        }
        rebuildList()
    }

    @objc private func handleToggleColorfulIcon() {
        PuppyIconRenderer.shared.isColorfulMenuBarEnabled.toggle()
        delegate?.popoverDidChangeStatusIconStyle()
        showToast(PuppyIconRenderer.shared.isColorfulMenuBarEnabled ? L10n.toastIconColor : L10n.toastIconMono)
    }

    @objc private func handleCycleSortMode() {
        let next = PortPupSettings.shared.sortMode.next
        PortPupSettings.shared.sortMode = next
        updateFilterPillStyles()
        rebuildList(force: true)
        showToast(L10n.t("排序: \(next.menuTitle)", "Sort: \(next.menuTitle)"))
    }

    @objc private func handleSelectSortMode(_ sender: NSMenuItem) {
        guard let mode = PortSortMode(rawValue: sender.tag) else { return }
        PortPupSettings.shared.sortMode = mode
        updateFilterPillStyles()
        rebuildList(force: true)
    }

    @objc private func handleSelectBadgeMode(_ sender: NSMenuItem) {
        guard let mode = MenuBarBadgeMode(rawValue: sender.tag) else { return }
        PortPupSettings.shared.menuBarBadgeMode = mode
        let visible = visibleSnapshotItems()
        let totalPorts = visible.reduce(0) { $0 + $1.uniquePorts.count }
        let totalBytes = visible.reduce(UInt64(0)) { $0 + $1.residentMemoryBytes }
        delegate?.popoverDidUpdateMetrics(devCount: snapshot.devCount, totalPorts: totalPorts, totalBytes: totalBytes)
    }

    @objc private func handleToggleDockerMapping() {
        PortPupSettings.shared.enableDockerMapping.toggle()
        performScan(force: true)
    }

    @objc private func handleToggleActiveConns() {
        PortPupSettings.shared.showActiveConnections.toggle()
        rebuildList(force: true)
    }

    @objc private func handleToggleSortControl() {
        PortPupSettings.shared.enableSortControl.toggle()
        updateFilterPillStyles()
    }

    @objc private func handleToggleBatchStop() {
        PortPupSettings.shared.enableBatchStopDev.toggle()
        awaitingBatchStopConfirm = false
        rebuildList(force: true)
    }

    @objc private func handleToggleCustomNotes() {
        PortPupSettings.shared.enableCustomNotes.toggle()
        rebuildList(force: true)
    }

    @objc private func handleToggleOptionFocus() {
        PortPupSettings.shared.enableOptionClickFocus.toggle()
        showToast(PortPupSettings.shared.enableOptionClickFocus
            ? L10n.t("已开启 ⌥+点击图标聚焦", "Option+Click focus enabled")
            : L10n.t("已关闭 ⌥+点击图标聚焦", "Option+Click focus disabled"))
    }

    @objc private func handleBatchStopDev() {
        let pinned = pinnedSignatures
        let targets = visibleSnapshotItems().filter {
            $0.category == .devService && !$0.isSystemProtected && !pinned.contains($0.pinSignature)
        }
        guard !targets.isEmpty else { return }

        if !awaitingBatchStopConfirm {
            awaitingBatchStopConfirm = true
            rebuildList(force: true)
            showToast(L10n.t("再次点击确认停止 \(targets.count) 个开发服务（已跳过置顶）", "Click again to stop \(targets.count) dev services"))
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                guard let self, self.awaitingBatchStopConfirm else { return }
                self.awaitingBatchStopConfirm = false
                self.rebuildList(force: true)
            }
            return
        }

        awaitingBatchStopConfirm = false
        var stopped = 0
        for item in targets {
            if LibProcScanner.shared.verifyProcessExists(pid: item.pid, expectedStartTime: item.startTime) {
                if kill(item.pid, SIGTERM) == 0 {
                    stopped += 1
                    expandedPIDs.remove(item.pid)
                }
            }
        }
        showToast(L10n.t("已优雅停止 \(stopped) 个开发服务", "Sent SIGTERM to \(stopped) dev services"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.performScan(force: true)
        }
    }

    @objc private func handleSelectLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let lang = AppLanguage(rawValue: raw) else { return }
        AppLanguage.current = lang
        lastListSignature = ""
        delegate?.popoverDidChangeStatusIconStyle()
        refreshUI()
    }

    @objc private func handleRestoreHidden() {
        hiddenSignatures = []
        refreshUI()
        showToast(L10n.t("已恢复所有隐藏的服务", "Restored all hidden services"))
    }

    @objc private func handleCopyTunnelInstall(_ sender: NSMenuItem) {
        guard let cmd = sender.representedObject as? String else { return }
        rowDidRequestCopy(cmd, feedback: L10n.t("已复制 \(cmd)", "Copied \(cmd)"))
    }

    @objc private func handleOpenExternalURL(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func handleQuit() {
        delegate?.popoverDidRequestQuit()
    }

    func expandFirstVisibleRowForPreview() {
        let items = visibleSnapshotItems()
        if let first = items.first(where: { !$0.isSystemProtected }) ?? items.first {
            expandedPIDs.insert(first.pid)
            rebuildList(force: true)
        }
    }

    // MARK: - ProcessRowViewDelegate

    func rowDidToggleExpand(pid: pid_t) {
        if expandedPIDs.contains(pid) {
            expandedPIDs.remove(pid)
        } else {
            expandedPIDs.insert(pid)
        }
        rebuildList()
    }

    func rowDidTogglePin(_ item: ResolvedProcessItem) {
        var set = pinnedSignatures
        let sig = item.pinSignature
        if set.contains(sig) {
            set.remove(sig)
            showToast(L10n.t("已取消置顶 \(item.displayName)", "Unpinned \(item.displayName)"))
        } else {
            set.insert(sig)
            showToast(L10n.t("已置顶 \(item.displayName)", "Pinned \(item.displayName)"))
        }
        pinnedSignatures = set
        rebuildList()
    }

    func rowDidRequestOpenURL(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    func rowDidRequestCopy(_ text: String, feedback: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        showToast(feedback)
    }

    func rowDidRequestRevealPath(_ path: String) {
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
    }

    func rowDidRequestOpenTerminal(_ path: String) {
        let dirURL = URL(fileURLWithPath: path)
        let preferredBundleIDs = [
            "com.mitchellh.ghostty",
            "dev.warp.Warp-Stable",
            "com.googlecode.iterm2",
            "com.apple.Terminal"
        ]
        for bid in preferredBundleIDs {
            if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                let config = NSWorkspace.OpenConfiguration()
                NSWorkspace.shared.open([dirURL], withApplicationAt: appURL, configuration: config, completionHandler: nil)
                return
            }
        }
        NSWorkspace.shared.open(dirURL)
    }

    func rowDidRequestHide(_ item: ResolvedProcessItem) {
        var set = hiddenSignatures
        set.insert(item.hideSignature)
        hiddenSignatures = set
        expandedPIDs.remove(item.pid)
        refreshUI()
        showToast(L10n.t("已隐藏 \(item.displayName)，可在底部恢复", "Hidden \(item.displayName) — restore below"))
    }

    func rowDidRequestStop(_ item: ResolvedProcessItem, force: Bool) {
        guard !item.isSystemProtected else { return }

        guard LibProcScanner.shared.verifyProcessExists(pid: item.pid, expectedStartTime: item.startTime) else {
            showToast(L10n.t("进程 PID \(item.pid) 已退出", "PID \(item.pid) already exited"))
            performScan()
            return
        }

        let signal: Int32 = force ? SIGKILL : SIGTERM
        let ret = kill(item.pid, signal)
        if ret == 0 {
            let msg = force
                ? L10n.t("已强杀 \(item.displayName) (PID \(item.pid))", "Killed \(item.displayName) (PID \(item.pid))")
                : L10n.t("已发送停止信号给 \(item.displayName)", "Sent SIGTERM to \(item.displayName)")
            showToast(msg)
            expandedPIDs.remove(item.pid)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                self?.performScan()
            }
        } else {
            let err = String(cString: strerror(errno))
            showToast(L10n.t("停止失败: \(err)", "Stop failed: \(err)"))
        }
    }

    func rowDidRequestLaunchTunnel(_ tool: DetectedTunnelTool, port: UInt16) {
        let cmd = tool.kind.commandString(port: port)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(cmd, forType: .string)

        let ok = TunnelServiceHelper.shared.launchInTerminal(tool: tool, port: port)
        if ok {
            showToast(L10n.t("已在终端启动 \(cmd)（命令已复制）", "Started \(cmd) in Terminal (copied)"))
        } else {
            showToast(L10n.t("已复制穿透命令: \(cmd)", "Copied tunnel command: \(cmd)"))
        }
    }

    func rowDidRequestEditNote(_ item: ResolvedProcessItem) {
        let alert = NSAlert()
        alert.window.appearance = NSAppearance(named: .darkAqua)
        alert.messageText = L10n.t("为「\(item.displayName)」添加备注", "Note for \(item.displayName)")
        alert.informativeText = L10n.t("留空保存即可清除备注，备注支持顶部搜索。", "Leave empty to clear. Notes are searchable.")
        alert.addButton(withTitle: L10n.t("保存", "Save"))
        alert.addButton(withTitle: L10n.t("取消", "Cancel"))

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        input.stringValue = PortPupSettings.shared.note(for: item.pinSignature) ?? ""
        input.placeholderString = L10n.t("例如：后台 BFF / 测试环境", "e.g. Auth BFF / Staging")
        alert.accessoryView = input
        alert.window.initialFirstResponder = input

        NSApp.activate(ignoringOtherApps: true)
        let res = alert.runModal()
        if res == .alertFirstButtonReturn {
            PortPupSettings.shared.setNote(input.stringValue, for: item.pinSignature)
            rebuildList(force: true)
            showToast(input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? L10n.t("已清除备注", "Note cleared")
                : L10n.t("备注已保存", "Note saved"))
        }
    }

    private func showToast(_ message: String) {
        toastHideWorkItem?.cancel()
        toastLabel.stringValue = "   \(message)   "
        toastLabel.isHidden = false
        toastLabel.alphaValue = 1.0

        let item = DispatchWorkItem { [weak self] in
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.25
                self?.toastLabel.animator().alphaValue = 0
            }, completionHandler: {
                self?.toastLabel.isHidden = true
            })
        }
        toastHideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: item)
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
