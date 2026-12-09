import AppKit
import Foundation

final class AppDelegate: NSObject, NSApplicationDelegate, PopoverViewControllerDelegate {
    static let showMenuBarCountKey = "PortPup.showMenuBarCount"

    private var statusItem: NSStatusItem!
    private var panel: FloatingGlassPanel?
    private var eventMonitor: Any?
    private var localKeyMonitor: Any?
    private var lastDevCount: Int = 0
    private var lastTotalPorts: Int = 0
    private var lastTotalBytes: UInt64 = 0
    private var isPanelPinned: Bool = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = PuppyIconRenderer.shared.defaultStatusImage
            button.imagePosition = .imageLeading
            button.toolTip = L10n.tooltipApp
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            refreshMenuBarTitle()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopGlobalClickMonitor()
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        // Trigger Watchdog spring animation on every click!
        PuppyIconRenderer.shared.triggerClickAnimation(on: sender)

        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            showQuickContextMenu(on: sender)
            return
        }

        let optionFocus = PortPupSettings.shared.enableOptionClickFocus
            && NSEvent.modifierFlags.contains(.option)

        if let panel, panel.isVisible {
            if optionFocus, let vc = panel.contentViewController as? PopoverViewController {
                vc.triggerOptionFocus()
            } else {
                closePanel()
            }
        } else {
            openPanel(relativeTo: sender, optionFocus: optionFocus)
        }
    }

    private func openPanel(relativeTo button: NSStatusBarButton, optionFocus: Bool = false) {
        isPanelPinned = false

        let size = NSSize(width: GlassTheme.panelWidth, height: GlassTheme.panelHeight)
        let targetOrigin = computePanelOrigin(relativeTo: button, size: size)
        let startOrigin = NSPoint(x: targetOrigin.x, y: targetOrigin.y + 8)

        let hudPanel = FloatingGlassPanel(contentRect: NSRect(origin: startOrigin, size: size))
        let vc = PopoverViewController()
        vc.delegate = self
        if optionFocus {
            vc.requestOptionFocusOnNextScan()
        }
        hudPanel.contentViewController = vc
        hudPanel.alphaValue = 0.0
        panel = hudPanel

        NSApp.activate(ignoringOtherApps: true)
        hudPanel.makeKeyAndOrderFront(nil)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            hudPanel.animator().alphaValue = 1.0
            hudPanel.animator().setFrame(NSRect(origin: targetOrigin, size: size), display: true)
        }

        startGlobalClickMonitor()
    }

    private func computePanelOrigin(relativeTo button: NSStatusBarButton, size: NSSize) -> NSPoint {
        guard let buttonWindow = button.window else {
            let screen = NSScreen.main ?? NSScreen.screens.first
            let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
            return NSPoint(x: vf.maxX - size.width - 16, y: vf.maxY - size.height - 10)
        }

        let buttonFrameOnScreen = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = buttonWindow.screen ?? NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var x = buttonFrameOnScreen.midX - size.width * 0.5
        let margin: CGFloat = 10
        if x + size.width > visibleFrame.maxX - margin {
            x = visibleFrame.maxX - size.width - margin
        }
        if x < visibleFrame.minX + margin {
            x = visibleFrame.minX + margin
        }

        let y = min(buttonFrameOnScreen.minY - size.height - 8, visibleFrame.maxY - size.height - 6)
        return NSPoint(x: round(x), y: round(y))
    }

    private func closePanel() {
        stopGlobalClickMonitor()
        guard let currentPanel = panel else { return }
        panel = nil
        isPanelPinned = false

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            currentPanel.animator().alphaValue = 0.0
        }, completionHandler: {
            currentPanel.orderOut(nil)
            // Release ViewController & all row views immediately on close to keep idle RAM tiny & CPU 0%!
            currentPanel.contentViewController = nil
            currentPanel.close()
        })
    }

    // MARK: - PopoverViewControllerDelegate

    func popoverDidRequestQuit() {
        NSApp.terminate(nil)
    }

    func popoverDidRequestClose() {
        closePanel()
    }

    func popoverDidTogglePinWindow(_ pinned: Bool) {
        isPanelPinned = pinned
        panel?.level = pinned ? .floating : .popUpMenu
    }

    func popoverDidChangeStatusIconStyle() {
        statusItem.button?.image = PuppyIconRenderer.shared.defaultStatusImage
        statusItem.button?.toolTip = L10n.tooltipApp
    }

    func popoverDidUpdateMetrics(devCount: Int, totalPorts: Int, totalBytes: UInt64) {
        lastDevCount = devCount
        lastTotalPorts = totalPorts
        lastTotalBytes = totalBytes
        refreshMenuBarTitle()
    }

    private func refreshMenuBarTitle() {
        guard let button = statusItem.button else { return }
        let mode = PortPupSettings.shared.menuBarBadgeMode
        let labelText: String? = {
            switch mode {
            case .iconOnly:
                return nil
            case .devCount:
                return lastDevCount > 0 ? " \(lastDevCount)" : nil
            case .portsAndMemory:
                guard lastTotalPorts > 0 else { return nil }
                let mb = Double(lastTotalBytes) / (1024.0 * 1024.0)
                let ramStr = mb >= 1024.0 ? String(format: "%.1fG", mb / 1024.0) : String(format: "%.0fM", mb)
                return " \(lastTotalPorts) · \(ramStr)"
            }
        }()

        if let labelText {
            button.imagePosition = .imageLeading
            button.attributedTitle = NSAttributedString(
                string: labelText,
                attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
                ]
            )
        } else {
            button.imagePosition = .imageOnly
            button.title = ""
        }
    }

    private func showQuickContextMenu(on button: NSStatusBarButton) {
        let menu = NSMenu()

        let openItem = NSMenuItem(title: L10n.menuOpenPanel, action: #selector(handleMenuOpen), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let launchItem = NSMenuItem(title: L10n.menuLaunchAtLogin, action: #selector(handleMenuToggleLaunch), keyEquivalent: "")
        launchItem.target = self
        launchItem.state = LaunchAtLoginManager.shared.isEnabled ? .on : .off
        menu.addItem(launchItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: L10n.menuQuit, action: #selector(handleMenuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func handleMenuOpen() {
        if let button = statusItem.button {
            openPanel(relativeTo: button)
        }
    }

    @objc private func handleMenuToggleLaunch() {
        LaunchAtLoginManager.shared.setEnabled(!LaunchAtLoginManager.shared.isEnabled)
    }

    @objc private func handleMenuQuit() {
        NSApp.terminate(nil)
    }

    private func startGlobalClickMonitor() {
        stopGlobalClickMonitor()
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, !self.isPanelPinned, self.panel?.isVisible == true else { return }
            self.closePanel()
        }
    }

    private func stopGlobalClickMonitor() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }
}
