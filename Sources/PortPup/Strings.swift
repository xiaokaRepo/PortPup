import Foundation

enum AppLanguage: String, CaseIterable {
    case system
    case zhHans
    case english

    static let defaultsKey = "PortPup.appLanguage"

    static var current: AppLanguage {
        get {
            guard let raw = UserDefaults.standard.string(forKey: defaultsKey),
                  let lang = AppLanguage(rawValue: raw) else {
                return .system
            }
            return lang
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey)
        }
    }

    var isChinese: Bool {
        switch self {
        case .zhHans: return true
        case .english: return false
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
            return preferred.hasPrefix("zh")
        }
    }
}

enum L10n {
    static var isZH: Bool { AppLanguage.current.isChinese }

    static func t(_ zh: String, _ en: String) -> String {
        isZH ? zh : en
    }

    static var appName: String { t("看门狗", "PortPup") }
    static var appSubtitleName: String { t("PortPup", "Watchdog") }

    static var catDev: String { t("开发与服务", "Dev & Services") }
    static var catApp: String { t("应用程序", "Applications") }
    static var catSystem: String { t("系统服务", "System") }

    static var filterAll: String { t("全部", "All") }
    static var filterDev: String { t("开发服务", "Dev") }
    static var filterLAN: String { t("局域网", "LAN") }
    static var filterApps: String { t("应用", "Apps") }

    static var scopeLocal: String { t("仅本机", "Local only") }
    static var scopeLAN: String { t("局域网可见", "LAN exposed") }
    static var allInterfacesV4: String { t("0.0.0.0 (全部网卡)", "0.0.0.0 (All)") }
    static var allInterfacesV6: String { t("[::] (全部网卡)", "[::] (All)") }

    static var scanning: String { t("正在扫描端口…", "Scanning ports…") }
    static var searchPlaceholder: String { t("搜索端口、服务名、命令、目录或 PID (⌘F)", "Search port, service, command, path, or PID (⌘F)") }
    static var tooltipApp: String { t("看门狗 (PortPup) — 本机端口管理", "PortPup — Local Port Manager") }
    static var tooltipRefresh: String { t("刷新监听端口 (⌘R)", "Refresh ports (⌘R)") }
    static var tooltipPinWindow: String { t("固定浮窗置顶", "Pin floating HUD") }
    static var tooltipUnpinWindow: String { t("取消浮窗置顶", "Unpin floating HUD") }
    static var tooltipCloseWindow: String { t("收起面板 (Esc)", "Close HUD (Esc)") }
    static var tooltipSettings: String { t("设置", "Settings") }
    static var tooltipQuit: String { t("退出看门狗", "Quit PortPup") }

    static var hudOverviewTitle: String { t("端口概览", "Port Overview") }
    static var hudLiveKernel: String { t("libproc · 实时", "libproc · Live") }
    static var hudListeningUnit: String { t("监听中", "listening") }
    static var hudMetricDev: String { t("开发服务", "Dev Services") }
    static var hudMetricLAN: String { t("局域网暴露", "LAN Exposed") }
    static var hudMetricTotalRAM: String { t("进程总内存", "Total RAM") }
    static var hudCardNetwork: String { t("本机网络", "Network") }
    static var hudCardSelfRAM: String { t("自身内存", "App RAM") }
    static var hudCardIdleCPU: String { t("空闲 CPU", "Idle CPU") }
    static var hudCardTunnels: String { t("穿透工具", "Tunnels") }
    static func hudTunnelsReady(_ n: Int) -> String { t("\(n) 个就绪", "\(n) ready") }
    static func footerUpdated(_ time: String) -> String { t("更新于 \(time)", "Updated \(time)") }

    static var emptyNoPorts: String { t("当前没有监听中的本机 TCP 端口", "No listening TCP ports found") }
    static func emptyNoMatches(_ query: String) -> String {
        t("未找到匹配「\(query)」的端口或服务", "No ports matching \"\(query)\"")
    }
    static var emptyFilter: String { t("当前筛选条件下暂无监听端口", "No ports in this filter") }

    static func summary(dev: Int, total: Int) -> String {
        t("\(dev) 个开发服务 · \(total) 个监听", "\(dev) dev · \(total) listening")
    }
    static func summaryLAN(_ count: Int) -> String {
        t("\(count) 个局域网可见", "\(count) LAN")
    }
    static func footer(time: String, mem: String) -> String {
        t("更新于 \(time) · 内存 \(mem)", "Updated \(time) · RAM \(mem)")
    }

    static var metaPackage: String { t("包信息", "Package") }
    static var metaScript: String { t("入口脚本", "Script") }
    static var metaCwd: String { t("工作目录", "Directory") }
    static var metaCmd: String { t("启动命令", "Command") }
    static var metaChain: String { t("进程链", "Tree") }
    static var metaStatus: String { t("状态", "Status") }
    static var metaDocker: String { t("容器", "Docker") }
    static var metaNote: String { t("备注", "Note") }

    static var btnOpen: String { t("打开", "Open") }
    static var btnCopy: String { t("复制", "Copy") }
    static var btnCopyLAN: String { t("局域网", "LAN URL") }
    static var btnCopyCmd: String { t("复制命令", "Cmd") }
    static var btnFinder: String { t("目录", "Finder") }
    static var btnTerminal: String { t("终端", "Term") }
    static var btnPin: String { t("置顶", "Pin") }
    static var btnPinned: String { t("已置顶", "Pinned") }
    static var btnHide: String { t("隐藏", "Hide") }
    static var btnStop: String { t("停止", "Stop") }
    static var btnKill: String { t("强杀", "Kill") }
    static var btnKillConfirm: String { t("确认?", "Sure?") }
    static var btnTunnel: String { t("内网穿透 ▾", "Tunnel ▾") }
    static var btnEditNote: String { t("备注...", "Note...") }
    static var protectedProcess: String { t("系统受保护进程", "Protected system process") }

    static var menuOpenPanel: String { t("打开看门狗面板", "Open PortPup") }
    static var menuLaunchAtLogin: String { t("开机自动启动", "Launch at Login") }
    static var menuCollapseSystem: String { t("默认折叠系统服务", "Collapse System Services") }
    static var menuColorfulIcon: String { t("菜单栏彩色看门狗图标", "Colorful Watchdog Icon") }
    static var menuShowPortCount: String { t("菜单栏显示统计", "Menu Bar Stats") }
    static var menuSortMode: String { t("列表排序方式", "Sort Order") }
    static var menuEnhancements: String { t("增强功能开关（按需开启）", "Features (Toggle on Demand)") }
    static var menuLanguage: String { t("界面语言", "Language") }
    static var menuLangAuto: String { t("跟随系统", "System Default") }
    static var menuTunnelTools: String { t("穿透服务联动", "Tunnel Integration") }
    static var menuRestoreHidden: String { t("恢复隐藏的服务", "Restore Hidden Services") }
    static var menuRefresh: String { t("刷新端口列表", "Refresh Ports") }
    static var menuQuit: String { t("退出看门狗", "Quit PortPup") }

    static var toastRefreshed: String { t("已刷新端口列表", "Ports refreshed") }
    static var toastCopiedCmd: String { t("已复制启动命令", "Command copied") }
    static var toastLaunchOn: String { t("已开启开机自启", "Launch at Login enabled") }
    static var toastLaunchOff: String { t("已关闭开机自启", "Launch at Login disabled") }
    static var toastLaunchFail: String { t("设置开机自启失败，请在系统设置中允许", "Failed — allow in System Settings") }
    static var toastIconColor: String { t("已切换为彩色看门狗图标", "Switched to colorful Watchdog icon") }
    static var toastIconMono: String { t("已切换为极简纯色图标", "Switched to monochrome Watchdog icon") }
}
