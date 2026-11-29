import AppKit
import Foundation

/// Supported external port-tunnel / sharing CLIs detected zero-bloat on demand.
enum TunnelToolKind: String, CaseIterable {
    case tailcat
    case cloudflared
    case tailscale
    case ngrok

    var displayName: String {
        switch self {
        case .tailcat: return "tailcat"
        case .cloudflared: return "cloudflared"
        case .tailscale: return "Tailscale"
        case .ngrok: return "ngrok"
        }
    }

    var shortTagline: String {
        switch self {
        case .tailcat:
            return L10n.t("免账号点对点 WireGuard 隧道", "Accountless P2P WireGuard tunnel")
        case .cloudflared:
            return L10n.t("生成免安装可预览公网 HTTPS 链接", "Instant public HTTPS preview URL")
        case .tailscale:
            return L10n.t("暴露给个人 Tailnet 设备", "Share securely on your Tailnet")
        case .ngrok:
            return L10n.t("临时公网 HTTP 调试隧道", "Temporary public HTTP tunnel")
        }
    }

    var installCommand: String {
        switch self {
        case .tailcat: return "brew install tailcat"
        case .cloudflared: return "brew install cloudflared"
        case .tailscale: return "brew install --cask tailscale"
        case .ngrok: return "brew install ngrok"
        }
    }

    var docsURL: URL {
        switch self {
        case .tailcat:
            return URL(string: "https://github.com/tailscale/tailcat")!
        case .cloudflared:
            return URL(string: "https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/do-more-with-tunnels/trycloudflare/")!
        case .tailscale:
            return URL(string: "https://tailscale.com/kb/1312/serve")!
        case .ngrok:
            return URL(string: "https://ngrok.com/")!
        }
    }

    var appBundlePaths: [String] {
        switch self {
        case .tailscale:
            return ["/Applications/Tailscale.app", ("~/Applications/Tailscale.app" as NSString).expandingTildeInPath]
        default:
            return []
        }
    }

    func commandString(port: UInt16) -> String {
        switch self {
        case .tailcat:
            return "tailcat serve \(port)"
        case .cloudflared:
            return "cloudflared tunnel --url http://127.0.0.1:\(port)"
        case .tailscale:
            return "tailscale serve \(port)"
        case .ngrok:
            return "ngrok http \(port)"
        }
    }

    func executionInvocation(executablePath: String?, port: UInt16) -> String {
        let bin = executablePath.map { shellQuote($0) } ?? rawValue
        switch self {
        case .tailcat:
            return "\(bin) serve \(port)"
        case .cloudflared:
            return "\(bin) tunnel --url http://127.0.0.1:\(port)"
        case .tailscale:
            return "\(bin) serve \(port)"
        case .ngrok:
            return "\(bin) http \(port)"
        }
    }

    private func shellQuote(_ value: String) -> String {
        "'\(value.replacingOccurrences(of: "'", with: "'\\''"))'"
    }
}

struct DetectedTunnelTool {
    let kind: TunnelToolKind
    let executablePath: String?
    let appURL: URL?

    var hasCLI: Bool { executablePath != nil }
}

/// Detects locally installed tunnel tools without bundling any binaries.
final class TunnelServiceHelper {
    static let shared = TunnelServiceHelper()

    private var cachedTools: [DetectedTunnelTool]?
    private var lastCheckDate: Date = .distantPast

    private init() {}

    func detectInstalledTools(forceRefresh: Bool = false) -> [DetectedTunnelTool] {
        if !forceRefresh, let cachedTools, Date().timeIntervalSince(lastCheckDate) < 15.0 {
            return cachedTools
        }

        let fm = FileManager.default
        let searchDirs = buildBinarySearchDirectories()
        var found: [DetectedTunnelTool] = []

        for kind in TunnelToolKind.allCases {
            var execPath: String?
            for dir in searchDirs {
                let candidate = (dir as NSString).appendingPathComponent(kind.rawValue)
                if fm.isExecutableFile(atPath: candidate) {
                    execPath = candidate
                    break
                }
            }

            if execPath == nil && kind == .tailscale {
                let macAppBin = "/Applications/Tailscale.app/Contents/MacOS/Tailscale"
                if fm.isExecutableFile(atPath: macAppBin) {
                    execPath = macAppBin
                }
            }

            var appURL: URL?
            for bundlePath in kind.appBundlePaths {
                if fm.fileExists(atPath: bundlePath) {
                    appURL = URL(fileURLWithPath: bundlePath)
                    break
                }
            }

            if execPath != nil || appURL != nil {
                found.append(DetectedTunnelTool(kind: kind, executablePath: execPath, appURL: appURL))
            }
        }

        cachedTools = found
        lastCheckDate = Date()
        return found
    }

    /// Launches the tunnel command in Terminal using a temporary `.command` runner script (no AppleEvents TCC needed).
    @discardableResult
    func launchInTerminal(tool: DetectedTunnelTool, port: UInt16) -> Bool {
        let displayCmd = tool.kind.commandString(port: port)
        let execCmd = tool.kind.executionInvocation(executablePath: tool.executablePath, port: port)

        let script = """
        #!/bin/bash
        export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/go/bin:$HOME/.local/bin:$PATH"
        clear
        echo "PortPup -> \(displayCmd)"
        echo "Press Ctrl+C to stop sharing port \(port)."
        echo ""
        \(execCmd)
        echo ""
        read -r -n 1 -p "Session ended. Press any key to close..."
        """

        let scriptName = "portpup-\(tool.kind.rawValue)-\(port).command"
        let scriptURL = FileManager.default.temporaryDirectory.appendingPathComponent(scriptName)
        do {
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        } catch {
            return false
        }

        if let terminalURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
            let config = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.open([scriptURL], withApplicationAt: terminalURL, configuration: config, completionHandler: nil)
            return true
        }
        return NSWorkspace.shared.open(scriptURL)
    }

    private func buildBinarySearchDirectories() -> [String] {
        var dirs: [String] = []
        var seen = Set<String>()

        func appendUnique(_ dir: String) {
            let expanded = (dir as NSString).expandingTildeInPath
            if !expanded.isEmpty && !seen.contains(expanded) {
                seen.insert(expanded)
                dirs.append(expanded)
            }
        }

        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for part in pathEnv.split(separator: ":") {
                appendUnique(String(part))
            }
        }

        for std in [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "~/.local/bin",
            "~/go/bin",
            "~/.orbstack/bin"
        ] {
            appendUnique(std)
        }

        return dirs
    }
}
