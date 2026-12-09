import Foundation

enum PortSortMode: Int, CaseIterable {
    case portAsc = 0
    case memoryDesc = 1
    case newestFirst = 2

    var title: String {
        switch self {
        case .portAsc: return L10n.t("端口", "Port")
        case .memoryDesc: return L10n.t("内存", "RAM")
        case .newestFirst: return L10n.t("最新", "Newest")
        }
    }

    var menuTitle: String {
        switch self {
        case .portAsc: return L10n.t("按端口号升序", "Port Number (Low → High)")
        case .memoryDesc: return L10n.t("按内存占用降序", "Memory Usage (High → Low)")
        case .newestFirst: return L10n.t("按最近启动优先", "Recently Started First")
        }
    }

    var next: PortSortMode {
        let all = Self.allCases
        let idx = (all.firstIndex(of: self) ?? 0) + 1
        return all[idx % all.count]
    }
}

enum MenuBarBadgeMode: Int, CaseIterable {
    case iconOnly = 0
    case devCount = 1
    case portsAndMemory = 2

    var title: String {
        switch self {
        case .iconOnly: return L10n.t("仅图标（极简 0 占用）", "Icon Only (Minimal)")
        case .devCount: return L10n.t("图标 + 开发服务数", "Icon + Dev Count")
        case .portsAndMemory: return L10n.t("图标 + 端口数与总内存", "Icon + Ports & Total RAM")
        }
    }
}

/// Centralized feature toggles and persistent user notes ("按需开启").
final class PortPupSettings {
    static let shared = PortPupSettings()

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let dockerMapping = "PortPup.enableDockerMapping"
        static let activeConnections = "PortPup.showActiveConnections"
        static let sortControl = "PortPup.enableSortControl"
        static let sortMode = "PortPup.sortMode"
        static let batchStopDev = "PortPup.enableBatchStopDev"
        static let customNotes = "PortPup.enableCustomNotes"
        static let optionClickFocus = "PortPup.enableOptionClickFocus"
        static let menuBarBadgeMode = "PortPup.menuBarBadgeMode"
        static let legacyShowCount = "PortPup.showMenuBarCount"
        static let notesDict = "PortPup.customNotesMap"
    }

    private init() {
        defaults.register(defaults: [
            Keys.dockerMapping: true,
            Keys.activeConnections: true,
            Keys.sortControl: true,
            Keys.sortMode: PortSortMode.portAsc.rawValue,
            Keys.batchStopDev: true,
            Keys.customNotes: true,
            Keys.optionClickFocus: true
        ])

        // Migrate legacy boolean showMenuBarCount if set before v1.3
        if defaults.object(forKey: Keys.menuBarBadgeMode) == nil,
           defaults.bool(forKey: Keys.legacyShowCount) {
            defaults.set(MenuBarBadgeMode.devCount.rawValue, forKey: Keys.menuBarBadgeMode)
        }
    }

    var enableDockerMapping: Bool {
        get { defaults.bool(forKey: Keys.dockerMapping) }
        set { defaults.set(newValue, forKey: Keys.dockerMapping) }
    }

    var showActiveConnections: Bool {
        get { defaults.bool(forKey: Keys.activeConnections) }
        set { defaults.set(newValue, forKey: Keys.activeConnections) }
    }

    var enableSortControl: Bool {
        get { defaults.bool(forKey: Keys.sortControl) }
        set { defaults.set(newValue, forKey: Keys.sortControl) }
    }

    var sortMode: PortSortMode {
        get { PortSortMode(rawValue: defaults.integer(forKey: Keys.sortMode)) ?? .portAsc }
        set { defaults.set(newValue.rawValue, forKey: Keys.sortMode) }
    }

    var enableBatchStopDev: Bool {
        get { defaults.bool(forKey: Keys.batchStopDev) }
        set { defaults.set(newValue, forKey: Keys.batchStopDev) }
    }

    var enableCustomNotes: Bool {
        get { defaults.bool(forKey: Keys.customNotes) }
        set { defaults.set(newValue, forKey: Keys.customNotes) }
    }

    var enableOptionClickFocus: Bool {
        get { defaults.bool(forKey: Keys.optionClickFocus) }
        set { defaults.set(newValue, forKey: Keys.optionClickFocus) }
    }

    var menuBarBadgeMode: MenuBarBadgeMode {
        get { MenuBarBadgeMode(rawValue: defaults.integer(forKey: Keys.menuBarBadgeMode)) ?? .iconOnly }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.menuBarBadgeMode)
            defaults.set(newValue != .iconOnly, forKey: Keys.legacyShowCount)
        }
    }

    // MARK: - Custom Notes Map

    var allNotes: [String: String] {
        defaults.dictionary(forKey: Keys.notesDict) as? [String: String] ?? [:]
    }

    func note(for signature: String) -> String? {
        guard enableCustomNotes else { return nil }
        let value = allNotes[signature]?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (value?.isEmpty == false) ? value : nil
    }

    func setNote(_ text: String?, for signature: String) {
        var map = allNotes
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            map.removeValue(forKey: signature)
        } else {
            map[signature] = trimmed
        }
        defaults.set(map, forKey: Keys.notesDict)
    }
}
