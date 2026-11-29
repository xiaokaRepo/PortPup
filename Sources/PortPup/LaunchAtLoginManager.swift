import Foundation
import ServiceManagement

final class LaunchAtLoginManager {
    static let shared = LaunchAtLoginManager()

    private let agentLabel = "com.portpup.app"

    private var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(agentLabel).plist")
    }

    private init() {}

    var isEnabled: Bool {
        if SMAppService.mainApp.status == .enabled {
            return true
        }
        return FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    @discardableResult
    func setEnabled(_ enabled: Bool) -> Bool {
        if enabled {
            // Try modern macOS 13+ SMAppService first
            do {
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                    removeFallbackLaunchAgent()
                    return true
                }
            } catch {
                // Fall back to user LaunchAgent plist when running ad-hoc / outside standard notarized bundle
            }
            return installFallbackLaunchAgent()
        } else {
            var ok = true
            if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                do {
                    try SMAppService.mainApp.unregister()
                } catch {
                    ok = false
                }
            }
            removeFallbackLaunchAgent()
            return ok
        }
    }

    private func installFallbackLaunchAgent() -> Bool {
        guard let executablePath = Bundle.main.executablePath else { return false }
        let dir = launchAgentURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let plist: [String: Any] = [
                "Label": agentLabel,
                "ProgramArguments": [executablePath],
                "RunAtLoad": true,
                "KeepAlive": false
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: launchAgentURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private func removeFallbackLaunchAgent() {
        try? FileManager.default.removeItem(at: launchAgentURL)
    }
}
