import AppKit
import Darwin
import Foundation

protocol PopoverViewControllerDelegate: AnyObject {
    func popoverDidRequestQuit()
    func popoverDidRequestClose()
    func popoverDidChangeStatusIconStyle()
    func popoverDidUpdatePortCount(_ count: Int)
}

final class PopoverViewController: NSViewController, NSSearchFieldDelegate, ProcessRowViewDelegate {
    weak var delegate: PopoverViewControllerDelegate?

    private var snapshot = ScanSnapshot(items: [], scannedAt: Date(), lanIPv4: nil)
    private var installedTunnelTools: [DetectedTunnelTool] = []
    private var searchQuery: String = ""
    private var activeFilter: QuickFilter = .all
    private var expandedPIDs = Set<pid_t>()
    private var collapsedCategories = Set<ProcessCategory>()

    private let collapseSystemKey = "PortPup.collapseSystemByDefault"
    private let hiddenSignaturesKey = "PortPup.hiddenSignatures"
    private let pinnedSignaturesKey = "PortPup.pinnedSignatures"

    private let titleLabel = NSTextField(labelWithString: L10n.appName)
    private let summaryLabel = NSTextField(labelWithString: L10n.scanning)
    private let refreshButton = NSButton()
    private let searchField = NSSearchField()
    private let filterBar = NSStackView()
    private var filterButtons: [QuickFilter: NSButton] = [:]
    private let scrollView = NSScrollView()
    private let listStack = NSStackView()
    private let footerStatusLabel = NSTextField(labelWithString: "")
    private let toastLabel = NSTextField(labelWithString: "")
    private var toastHideWorkItem: DispatchWorkItem?
    private var autoRefreshTimer: Timer?
    private var keyMonitor: Any?

    private let scanQueue = DispatchQueue(label: "com.portpup.scanner", qos: .userInitiated)
    private var isScanning = false

    private var hiddenSignatures: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: hiddenSignaturesKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: hiddenSignaturesKey) }
    }

    private var pinnedSignatures: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: pinnedSignaturesKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: pinnedSignaturesKey) }
    }

    override func loadView() {
        let root = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 424, height: 536))
        root.material = .popover
        root.blendingMode = .behindWindow
        root.state = .active
        self.view = root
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

        // Only poll every 4 seconds WHILE the popover is visible (zero idle CPU when closed!)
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
            if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "f" {
                self.view.window?.makeFirstResponder(self.searchField)
                return nil
            }
            if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "r" {
                self.handleManualRefresh()
                return nil
            }
            if event.keyCode == 53 { // Esc
                if !self.searchField.stringValue.isEmpty {
                    self.searchField.stringValue = ""
                    self.searchQuery = ""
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
        let headerView = buildHeader()
        let searchContainer = buildSearchBar()
        let filterContainer = buildFilterBar()
        let footerView = buildFooter()

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let clipDoc = FlippedView()
        clipDoc.translatesAutoresizingMaskIntoConstraints = false

        listStack.orientation = .vertical
        listStack.alignment = .leading
        listStack.spacing = 4
        listStack.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 10, right: 8)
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

        let topSep = makeSeparator()
        let bottomSep = makeSeparator()

        toastLabel.translatesAutoresizingMaskIntoConstraints = false
        toastLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        toastLabel.textColor = .white
        toastLabel.alignment = .center
        toastLabel.wantsLayer = true
        toastLabel.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.78).cgColor
        toastLabel.layer?.cornerRadius = 10
        toastLabel.isHidden = true

        view.addSubview(headerView)
        view.addSubview(topSep)
        view.addSubview(searchContainer)
        view.addSubview(filterContainer)
        view.addSubview(scrollView)
        view.addSubview(bottomSep)
        view.addSubview(footerView)
        view.addSubview(toastLabel)

        NSLayoutConstraint.activate([
            headerView.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            headerView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            headerView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),

            topSep.topAnchor.constraint(equalTo: headerView.bottomAnchor, constant: 10),
            topSep.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topSep.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            searchContainer.topAnchor.constraint(equalTo: topSep.bottomAnchor, constant: 8),
            searchContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            searchContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),

            filterContainer.topAnchor.constraint(equalTo: searchContainer.bottomAnchor, constant: 7),
            filterContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            filterContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            filterContainer.heightAnchor.constraint(equalToConstant: 24),

            scrollView.topAnchor.constraint(equalTo: filterContainer.bottomAnchor, constant: 5),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomSep.topAnchor),

            bottomSep.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomSep.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomSep.bottomAnchor.constraint(equalTo: footerView.topAnchor),

            footerView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            footerView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            footerView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8),
            footerView.heightAnchor.constraint(equalToConstant: 26),

            toastLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toastLabel.bottomAnchor.constraint(equalTo: bottomSep.topAnchor, constant: -10),
            toastLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 120),
            toastLabel.heightAnchor.constraint(equalToConstant: 24)
        ])
    }

    private func buildHeader() -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false

        let emblemView = NSImageView()
        emblemView.image = PuppyIconRenderer.shared.renderEmblemImage(size: NSSize(width: 32, height: 32), withBackground: true)
        emblemView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            emblemView.widthAnchor.constraint(equalToConstant: 32),
            emblemView.heightAnchor.constraint(equalToConstant: 32)
        ])

        titleLabel.stringValue = L10n.appName
        titleLabel.font = NSFont.systemFont(ofSize: 15, weight: .bold)
        titleLabel.textColor = .labelColor

        summaryLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .regular)
        summaryLabel.textColor = .secondaryLabelColor
        summaryLabel.lineBreakMode = .byTruncatingTail

        let titleStack = NSStackView(views: [titleLabel, summaryLabel])
        titleStack.orientation = .vertical
        titleStack.alignment = .leading
        titleStack.spacing = 1
        titleStack.translatesAutoresizingMaskIntoConstraints = false

        refreshButton.bezelStyle = .inline
        refreshButton.isBordered = false
        refreshButton.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: L10n.tooltipRefresh)
        refreshButton.contentTintColor = .secondaryLabelColor
        refreshButton.toolTip = L10n.tooltipRefresh
        refreshButton.target = self
        refreshButton.action = #selector(handleManualRefresh)
        refreshButton.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(emblemView)
        container.addSubview(titleStack)
        container.addSubview(refreshButton)

        NSLayoutConstraint.activate([
            emblemView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            emblemView.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            titleStack.leadingAnchor.constraint(equalTo: emblemView.trailingAnchor, constant: 10),
            titleStack.topAnchor.constraint(equalTo: container.topAnchor),
            titleStack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            titleStack.trailingAnchor.constraint(lessThanOrEqualTo: refreshButton.leadingAnchor, constant: -8),

            refreshButton.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            refreshButton.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            refreshButton.widthAnchor.constraint(equalToConstant: 24),
            refreshButton.heightAnchor.constraint(equalToConstant: 24)
        ])
        return container
    }

    private func buildSearchBar() -> NSView {
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.placeholderString = L10n.searchPlaceholder
        searchField.font = NSFont.systemFont(ofSize: 12.5)
        searchField.delegate = self
        searchField.sendsWholeSearchString = false
        searchField.sendsSearchStringImmediately = true
        searchField.focusRingType = .none
        return searchField
    }

    private func buildFilterBar() -> NSView {
        filterBar.orientation = .horizontal
        filterBar.alignment = .centerY
        filterBar.spacing = 6
        filterBar.translatesAutoresizingMaskIntoConstraints = false

        for filter in QuickFilter.allCases {
            let btn = NSButton(title: filter.title, target: self, action: #selector(handleSelectFilter(_:)))
            btn.tag = filter.rawValue
            btn.isBordered = false
            btn.wantsLayer = true
            btn.layer?.cornerRadius = 11
            btn.font = NSFont.systemFont(ofSize: 11, weight: .medium)
            btn.translatesAutoresizingMaskIntoConstraints = false
            btn.heightAnchor.constraint(equalToConstant: 22).isActive = true
            filterButtons[filter] = btn
            filterBar.addArrangedSubview(btn)
        }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        filterBar.addArrangedSubview(spacer)

        updateFilterPillStyles()
        return filterBar
    }

    private func updateFilterPillStyles() {
        let visibleItems = visibleSnapshotItems()
        let devCount = visibleItems.filter { $0.category == .devService }.count
        let lanCount = visibleItems.filter { $0.hasLANExposure }.count
        let appCount = visibleItems.filter { $0.category == .app }.count

        for filter in QuickFilter.allCases {
            guard let btn = filterButtons[filter] else { continue }
            let isSelected = (filter == activeFilter)

            let title: String = {
                switch filter {
                case .all: return "  \(filter.title) (\(visibleItems.count))  "
                case .dev: return "  \(filter.title) (\(devCount))  "
                case .lan: return lanCount > 0 ? "  \(filter.title) (\(lanCount))  " : "  \(filter.title)  "
                case .apps: return "  \(filter.title) (\(appCount))  "
                }
            }()

            let textColor: NSColor
            let bgColor: NSColor
            if isSelected {
                bgColor = filter == .lan
                    ? NSColor.systemOrange.withAlphaComponent(0.26)
                    : NSColor.labelColor.withAlphaComponent(0.14)
                textColor = filter == .lan ? .systemOrange : .labelColor
            } else {
                bgColor = NSColor.labelColor.withAlphaComponent(0.055)
                textColor = (filter == .lan && lanCount > 0) ? .systemOrange : .secondaryLabelColor
            }

            btn.layer?.backgroundColor = bgColor.cgColor
            btn.attributedTitle = NSAttributedString(
                string: title,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11, weight: isSelected ? .semibold : .medium),
                    .foregroundColor: textColor
                ]
            )
        }
    }

    private func buildFooter() -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false

        footerStatusLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        footerStatusLabel.textColor = .tertiaryLabelColor
        footerStatusLabel.translatesAutoresizingMaskIntoConstraints = false

        let settingsBtn = NSButton()
        settingsBtn.bezelStyle = .inline
        settingsBtn.isBordered = false
        settingsBtn.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: L10n.tooltipSettings)
        settingsBtn.contentTintColor = .secondaryLabelColor
        settingsBtn.toolTip = L10n.tooltipSettings
        settingsBtn.target = self
        settingsBtn.action = #selector(handleOpenSettings(_:))
        settingsBtn.translatesAutoresizingMaskIntoConstraints = false

        let quitBtn = NSButton()
        quitBtn.bezelStyle = .inline
        quitBtn.isBordered = false
        quitBtn.image = NSImage(systemSymbolName: "power", accessibilityDescription: L10n.tooltipQuit)
        quitBtn.contentTintColor = .secondaryLabelColor
        quitBtn.toolTip = L10n.tooltipQuit
        quitBtn.target = self
        quitBtn.action = #selector(handleQuit)
        quitBtn.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(footerStatusLabel)
        container.addSubview(settingsBtn)
        container.addSubview(quitBtn)

        NSLayoutConstraint.activate([
            footerStatusLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            footerStatusLabel.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            quitBtn.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            quitBtn.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            quitBtn.widthAnchor.constraint(equalToConstant: 22),
            quitBtn.heightAnchor.constraint(equalToConstant: 22),

            settingsBtn.trailingAnchor.constraint(equalTo: quitBtn.leadingAnchor, constant: -8),
            settingsBtn.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            settingsBtn.widthAnchor.constraint(equalToConstant: 22),
            settingsBtn.heightAnchor.constraint(equalToConstant: 22)
        ])
        return container
    }

    private func makeSeparator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        box.translatesAutoresizingMaskIntoConstraints = false
        return box
    }

    // MARK: - Scanning & Rendering

    func performScan() {
        guard !isScanning else { return }
        isScanning = true

        scanQueue.async { [weak self] in
            let raw = LibProcScanner.shared.scanListeningProcesses()
            let lanIP = LibProcScanner.shared.localLANIPv4()
            let detectedTools = TunnelServiceHelper.shared.detectInstalledTools(forceRefresh: true)
            let resolved = raw.map { ServiceResolver.shared.resolve($0) }
                .sorted { lhs, rhs in
                    if lhs.category != rhs.category { return lhs.category < rhs.category }
                    if lhs.primaryPort != rhs.primaryPort { return lhs.primaryPort < rhs.primaryPort }
                    return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
                }

            let newSnapshot = ScanSnapshot(items: resolved, scannedAt: Date(), lanIPv4: lanIP)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isScanning = false
                self.snapshot = newSnapshot
                self.installedTunnelTools = detectedTools
                self.delegate?.popoverDidUpdatePortCount(newSnapshot.devCount)
                self.refreshUI()
            }
        }
    }

    private func refreshUI() {
        titleLabel.stringValue = L10n.appName
        searchField.placeholderString = L10n.searchPlaceholder
        refreshButton.toolTip = L10n.tooltipRefresh
        for filter in QuickFilter.allCases {
            filterButtons[filter]?.title = filter.title
        }
        updateHeaderAndFooter()
        updateFilterPillStyles()
        rebuildList()
    }

    private func visibleSnapshotItems() -> [ResolvedProcessItem] {
        let hidden = hiddenSignatures
        if hidden.isEmpty { return snapshot.items }
        return snapshot.items.filter { !hidden.contains($0.hideSignature) }
    }

    private func updateHeaderAndFooter() {
        let visible = visibleSnapshotItems()
        let devCount = visible.filter { $0.category == .devService }.count
        let totalPorts = visible.reduce(0) { $0 + $1.uniquePorts.count }
        let lanPorts = visible.reduce(0) { acc, item in
            acc + Set(item.endpoints.filter { $0.isLANExposed }.map { $0.port }).count
        }

        let attr = NSMutableAttributedString()
        let baseAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.5),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        attr.append(NSAttributedString(string: L10n.summary(dev: devCount, total: totalPorts), attributes: baseAttrs))
        if lanPorts > 0 {
            attr.append(NSAttributedString(string: " · ", attributes: baseAttrs))
            attr.append(NSAttributedString(string: L10n.summaryLAN(lanPorts), attributes: [
                .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
                .foregroundColor: NSColor.systemOrange
            ]))
        }
        summaryLabel.attributedStringValue = attr

        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        let selfMem = formattedSelfMemory()
        footerStatusLabel.stringValue = L10n.footer(time: df.string(from: snapshot.scannedAt), mem: selfMem)
    }

    private func formattedSelfMemory() -> String {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<natural_t>.stride)
        let kerr = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        guard kerr == KERN_SUCCESS else { return "-" }
        let mb = Double(info.phys_footprint) / (1024.0 * 1024.0)
        return String(format: "%.1f MB", mb)
    }

    private func rebuildList() {
        let savedScrollOrigin = scrollView.contentView.bounds.origin

        for sub in listStack.arrangedSubviews {
            listStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }

        let baseItems = visibleSnapshotItems().filter { item in
            switch activeFilter {
            case .all: return true
            case .dev: return item.category == .devService
            case .lan: return item.hasLANExposure
            case .apps: return item.category == .app
            }
        }
        let filtered = baseItems.filter { $0.matches(query: searchQuery) }

        if filtered.isEmpty {
            let emptyText: String
            if !searchQuery.isEmpty {
                emptyText = L10n.emptyNoMatches(searchQuery)
            } else if activeFilter != .all {
                emptyText = L10n.emptyFilter
            } else {
                emptyText = L10n.emptyNoPorts
            }
            let emptyLabel = NSTextField(labelWithString: emptyText)
            emptyLabel.font = NSFont.systemFont(ofSize: 12.5)
            emptyLabel.textColor = .tertiaryLabelColor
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
            box.widthAnchor.constraint(equalTo: listStack.widthAnchor, constant: -16).isActive = true
            return
        }

        let forceExpand = !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || activeFilter != .all
        let pinned = pinnedSignatures

        for category in ProcessCategory.allCases {
            let groupItems = filtered
                .filter { $0.category == category }
                .sorted { lhs, rhs in
                    let lp = pinned.contains(lhs.pinSignature)
                    let rp = pinned.contains(rhs.pinSignature)
                    if lp != rp { return lp && !rp }
                    if lhs.primaryPort != rhs.primaryPort { return lhs.primaryPort < rhs.primaryPort }
                    return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
                }
            guard !groupItems.isEmpty else { continue }

            let isCollapsed = !forceExpand && collapsedCategories.contains(category)
            let sectionHeader = buildSectionHeader(category: category, count: groupItems.count, isCollapsed: isCollapsed)
            listStack.addArrangedSubview(sectionHeader)
            sectionHeader.widthAnchor.constraint(equalTo: listStack.widthAnchor, constant: -16).isActive = true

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
                    row.widthAnchor.constraint(equalTo: listStack.widthAnchor, constant: -16).isActive = true
                }
            }
        }

        view.layoutSubtreeIfNeeded()
        scrollView.contentView.scroll(to: savedScrollOrigin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func buildSectionHeader(category: ProcessCategory, count: Int, isCollapsed: Bool) -> NSView {
        let btn = NSButton()
        btn.isBordered = false
        btn.title = ""
        btn.tag = category.rawValue
        btn.target = self
        btn.action = #selector(handleToggleSection(_:))
        btn.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = NSTextField(labelWithString: category.title)
        titleLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        titleLabel.textColor = .tertiaryLabelColor
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let countLabel = NSTextField(labelWithString: "\(count)  \(isCollapsed ? "›" : "⌄")")
        countLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        countLabel.textColor = .tertiaryLabelColor
        countLabel.translatesAutoresizingMaskIntoConstraints = false

        let line = NSView()
        line.wantsLayer = true
        line.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
        line.translatesAutoresizingMaskIntoConstraints = false

        btn.addSubview(titleLabel)
        btn.addSubview(line)
        btn.addSubview(countLabel)

        NSLayoutConstraint.activate([
            btn.heightAnchor.constraint(equalToConstant: 24),
            titleLabel.leadingAnchor.constraint(equalTo: btn.leadingAnchor, constant: 6),
            titleLabel.centerYAnchor.constraint(equalTo: btn.centerYAnchor),

            line.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 8),
            line.trailingAnchor.constraint(equalTo: countLabel.leadingAnchor, constant: -8),
            line.centerYAnchor.constraint(equalTo: btn.centerYAnchor),
            line.heightAnchor.constraint(equalToConstant: 0.5),

            countLabel.trailingAnchor.constraint(equalTo: btn.trailingAnchor, constant: -6),
            countLabel.centerYAnchor.constraint(equalTo: btn.centerYAnchor)
        ])

        return btn
    }

    // MARK: - Search & Controls

    func controlTextDidChange(_ obj: Notification) {
        searchQuery = searchField.stringValue
        rebuildList()
    }

    @objc private func handleSelectFilter(_ sender: NSButton) {
        guard let filter = QuickFilter(rawValue: sender.tag) else { return }
        activeFilter = filter
        updateFilterPillStyles()
        rebuildList()
    }

    @objc private func handleManualRefresh() {
        performScan()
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

        let countBadgeItem = NSMenuItem(title: L10n.menuShowPortCount, action: #selector(handleToggleShowCount), keyEquivalent: "")
        countBadgeItem.target = self
        countBadgeItem.state = UserDefaults.standard.bool(forKey: AppDelegate.showMenuBarCountKey) ? .on : .off
        menu.addItem(countBadgeItem)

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

        let refreshItem = NSMenuItem(title: L10n.menuRefresh, action: #selector(handleManualRefresh), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1"
        let aboutItem = NSMenuItem(title: "\(L10n.appName) (PortPup) v\(version)", action: nil, keyEquivalent: "")
        aboutItem.isEnabled = false
        menu.addItem(aboutItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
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

    @objc private func handleToggleShowCount() {
        let next = !UserDefaults.standard.bool(forKey: AppDelegate.showMenuBarCountKey)
        UserDefaults.standard.set(next, forKey: AppDelegate.showMenuBarCountKey)
        delegate?.popoverDidUpdatePortCount(visibleSnapshotItems().filter { $0.category == .devService }.count)
    }

    @objc private func handleSelectLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let lang = AppLanguage(rawValue: raw) else { return }
        AppLanguage.current = lang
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
        // Prefer Ghostty / Warp / iTerm / Terminal automatically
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
        showToast(L10n.t("已隐藏 \(item.displayName)，可在设置中恢复", "Hidden \(item.displayName) — restore in Settings"))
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

    private func showToast(_ message: String) {
        toastHideWorkItem?.cancel()
        toastLabel.stringValue = "  \(message)  "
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
