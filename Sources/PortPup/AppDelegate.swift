import AppKit
import Foundation

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, PopoverViewControllerDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover?
    private var eventMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = PuppyIconRenderer.shared.defaultStatusImage
            button.imagePosition = .imageOnly
            button.toolTip = L10n.tooltipApp
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopGlobalClickMonitor()
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        // Trigger cute dog-with-bone micro-wiggle on every click!
        PuppyIconRenderer.shared.triggerClickAnimation(on: sender)

        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            showQuickContextMenu(on: sender)
            return
        }

        if let popover, popover.isShown {
            closePopover()
        } else {
            openPopover(relativeTo: sender)
        }
    }

    private func openPopover(relativeTo button: NSStatusBarButton) {
        // Create Popover & ViewController lazily so idle memory stays ultra-low (~15 MB)!
        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.contentSize = NSSize(width: 424, height: 536)
        pop.delegate = self

        let vc = PopoverViewController()
        vc.delegate = self
        pop.contentViewController = vc
        popover = pop

        NSApp.activate(ignoringOtherApps: true)
        pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        startGlobalClickMonitor()
    }

    private func closePopover() {
        popover?.performClose(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        stopGlobalClickMonitor()
        // Release ViewController & all row views immediately on close to keep idle RAM tiny!
        popover?.contentViewController = nil
        popover = nil
    }

    func popoverDidRequestQuit() {
        NSApp.terminate(nil)
    }

    func popoverDidRequestClose() {
        closePopover()
    }

    func popoverDidChangeStatusIconStyle() {
        statusItem.button?.image = PuppyIconRenderer.shared.defaultStatusImage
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
            openPopover(relativeTo: button)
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
            if self?.popover?.isShown == true {
                self?.closePopover()
            }
        }
    }

    private func stopGlobalClickMonitor() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }
}
