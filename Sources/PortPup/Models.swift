import AppKit
import Foundation

enum ProcessCategory: Int, CaseIterable, Comparable {
    case devService = 0
    case app = 1
    case system = 2

    static func < (lhs: ProcessCategory, rhs: ProcessCategory) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var title: String {
        switch self {
        case .devService: return L10n.catDev
        case .app: return L10n.catApp
        case .system: return L10n.catSystem
        }
    }
}

enum QuickFilter: Int, CaseIterable {
    case all = 0
    case dev = 1
    case lan = 2
    case apps = 3

    var title: String {
        switch self {
        case .all: return L10n.filterAll
        case .dev: return L10n.filterDev
        case .lan: return L10n.filterLAN
        case .apps: return L10n.filterApps
        }
    }
}

struct ListeningEndpoint: Hashable {
    let port: UInt16
    let address: String
    let isIPv6: Bool
    let isLANExposed: Bool

    var displayAddress: String {
        if address == "0.0.0.0" || address == "::" || address == "*" {
            return isIPv6 ? L10n.allInterfacesV6 : L10n.allInterfacesV4
        }
        return address
    }

    var scopeLabel: String {
        isLANExposed ? L10n.scopeLAN : L10n.scopeLocal
    }

    var localURL: URL? {
        URL(string: "http://127.0.0.1:\(port)")
    }
}

struct ParentProcessInfo: Hashable {
    let pid: pid_t
    let name: String
}

struct RawListeningProcess {
    let pid: pid_t
    let ppid: pid_t
    let uid: uid_t
    let processName: String
    let executablePath: String
    let currentDirectory: String
    let arguments: [String]
    let startTime: Date?
    let residentMemoryBytes: UInt64
    let endpoints: [ListeningEndpoint]
    let activeConnectionsByPort: [UInt16: Int]
    let parentChain: [ParentProcessInfo]
}

struct ResolvedProcessItem: Identifiable {
    let id: String
    let pid: pid_t
    let ppid: pid_t
    let category: ProcessCategory
    let displayName: String
    let subtitle: String
    let runtimeTag: String?
    let frameworkTag: String?
    let packageName: String?
    let packageVersion: String?
    let packageDescription: String?
    let projectRoot: String?
    let scriptPath: String?
    let currentDirectory: String
    let executablePath: String
    let commandLine: String
    let processName: String
    let parentChain: [ParentProcessInfo]
    let startTime: Date?
    let residentMemoryBytes: UInt64
    let endpoints: [ListeningEndpoint]
    let activeConnectionsByPort: [UInt16: Int]
    let dockerBindings: [DockerPortBinding]
    let iconPath: String?
    let isSystemProtected: Bool

    var hideSignature: String {
        "\(processName)|\(displayName)|\(primaryPort)"
    }

    var pinSignature: String {
        "\(processName)|\(displayName)"
    }

    var isRecentlyStarted: Bool {
        guard let startTime else { return false }
        return Date().timeIntervalSince(startTime) < 120
    }

    var primaryPort: UInt16 {
        endpoints.first?.port ?? 0
    }

    var hasLANExposure: Bool {
        endpoints.contains(where: { $0.isLANExposed })
    }

    var totalActiveConnections: Int {
        activeConnectionsByPort.values.reduce(0, +)
    }

    var uniquePorts: [UInt16] {
        var seen = Set<UInt16>()
        var result: [UInt16] = []
        for ep in endpoints {
            if seen.insert(ep.port).inserted {
                result.append(ep.port)
            }
        }
        return result
    }

    var formattedMemory: String {
        let mb = Double(residentMemoryBytes) / (1024.0 * 1024.0)
        if mb < 1.0 {
            let kb = Double(residentMemoryBytes) / 1024.0
            return String(format: "%.0f KB", kb)
        } else if mb >= 1024.0 {
            return String(format: "%.1f GB", mb / 1024.0)
        } else {
            return String(format: "%.0f MB", mb)
        }
    }

    var formattedUptime: String {
        guard let startTime else { return "" }
        let seconds = max(0, Int(Date().timeIntervalSince(startTime)))
        if seconds < 60 { return "\(seconds)s" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h" }
        let days = hours / 24
        return "\(days)d"
    }

    func matches(query: String) -> Bool {
        var q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.hasPrefix(":") && q.count > 1 {
            q = String(q.dropFirst())
        }
        if q.isEmpty { return true }
        if String(pid).contains(q) { return true }
        if endpoints.contains(where: { String($0.port).contains(q) || $0.address.lowercased().contains(q) }) {
            return true
        }
        if displayName.lowercased().contains(q) { return true }
        if subtitle.lowercased().contains(q) { return true }
        if processName.lowercased().contains(q) { return true }
        if commandLine.lowercased().contains(q) { return true }
        if currentDirectory.lowercased().contains(q) { return true }
        if let runtimeTag, runtimeTag.lowercased().contains(q) { return true }
        if let frameworkTag, frameworkTag.lowercased().contains(q) { return true }
        if let packageName, packageName.lowercased().contains(q) { return true }
        if let scriptPath, scriptPath.lowercased().contains(q) { return true }
        if parentChain.contains(where: { $0.name.lowercased().contains(q) }) { return true }
        if dockerBindings.contains(where: { $0.containerName.lowercased().contains(q) || $0.image.lowercased().contains(q) }) { return true }
        if let note = PortPupSettings.shared.note(for: pinSignature), note.lowercased().contains(q) { return true }
        return false
    }
}

struct ScanSnapshot {
    let items: [ResolvedProcessItem]
    let scannedAt: Date
    let lanIPv4: String?

    var devCount: Int {
        items.filter { $0.category == .devService }.count
    }

    var totalListeningPorts: Int {
        items.reduce(0) { $0 + $1.uniquePorts.count }
    }

    var lanExposedPorts: Int {
        items.reduce(0) { acc, item in
            let lanPorts = Set(item.endpoints.filter { $0.isLANExposed }.map { $0.port })
            return acc + lanPorts.count
        }
    }
}
