import Foundation

final class ServiceResolver {
    static let shared = ServiceResolver()

    private struct PackageMeta {
        let name: String
        let version: String?
        let description: String?
        let framework: String?
        let rootPath: String
    }

    private let homeDir: String = NSHomeDirectory()
    private let bundleNameCache: NSCache<NSString, NSString> = {
        let c = NSCache<NSString, NSString>()
        c.countLimit = 64
        return c
    }()

    private let systemProcessNames: Set<String> = [
        "ControlCenter", "rapportd", "sharingd", "AirPlayXPCHelper", "mDNSResponder",
        "remoted", "apsd", "identityservicesd", "WiFiAgent", "bluetoothd",
        "cupsd", "launchd", "netbiosd", "smbd", "ARDAgent", "screensharingd",
        "UniversalControl", "ContinuityCaptureAgent", "SidecarRelay", "mediaremoted",
        "SystemUIServer", "Finder", "loginwindow", "WindowServer", "NotificationCenter"
    ]

    private let scriptRuntimes: [String: String] = [
        "node": "Node",
        "nodejs": "Node",
        "bun": "Bun",
        "deno": "Deno",
        "tsx": "Node",
        "ts-node": "Node",
        "python": "Python",
        "python3": "Python",
        "python3.10": "Python",
        "python3.11": "Python",
        "python3.12": "Python",
        "python3.13": "Python",
        "pypy3": "Python",
        "uvicorn": "Python",
        "gunicorn": "Python",
        "ruby": "Ruby",
        "php": "PHP",
        "java": "Java",
        "dotnet": ".NET",
        "beam.smp": "Elixir/Erlang",
        "perl": "Perl"
    ]

    private let knownServices: [String: (name: String, tag: String)] = [
        "postgres": ("PostgreSQL", "DB"),
        "mysqld": ("MySQL", "DB"),
        "mariadbd": ("MariaDB", "DB"),
        "mongod": ("MongoDB", "DB"),
        "redis-server": ("Redis", "Cache"),
        "valkey-server": ("Valkey", "Cache"),
        "memcached": ("Memcached", "Cache"),
        "clickhouse-server": ("ClickHouse", "DB"),
        "ollama": ("Ollama", "AI"),
        "llama-server": ("llama.cpp Server", "AI"),
        "vllm": ("vLLM", "AI"),
        "nginx": ("Nginx", "Proxy"),
        "caddy": ("Caddy", "Proxy"),
        "traefik": ("Traefik", "Proxy"),
        "haproxy": ("HAProxy", "Proxy"),
        "httpd": ("Apache", "Web"),
        "docker-proxy": ("Docker Proxy", "Docker"),
        "com.docker.backend": ("Docker Desktop", "Docker"),
        "orbstack": ("OrbStack", "Docker"),
        "OrbStack Helper": ("OrbStack", "Docker"),
        "mihomo": ("Mihomo Proxy", "Proxy"),
        "clash": ("Clash Proxy", "Proxy"),
        "clash-meta": ("Clash Meta", "Proxy"),
        "sing-box": ("sing-box", "Proxy"),
        "xray": ("Xray", "Proxy"),
        "v2ray": ("V2Ray", "Proxy"),
        "cloudflared": ("Cloudflare Tunnel", "Tunnel"),
        "ngrok": ("ngrok", "Tunnel"),
        "frpc": ("frp Client", "Tunnel"),
        "frps": ("frp Server", "Tunnel"),
        "tailscaled": ("Tailscale", "VPN"),
        "esbuild": ("esbuild", "Build"),
        "hugo": ("Hugo Server", "Web"),
        "vite": ("Vite", "Web"),
        "storybook": ("Storybook", "Web"),
        "nats-server": ("NATS", "MQ"),
        "rabbitmq": ("RabbitMQ", "MQ"),
        "minio": ("MinIO", "Storage"),
        "prometheus": ("Prometheus", "Metrics"),
        "grafana": ("Grafana", "Metrics")
    ]

    private init() {}

    func resolve(_ raw: RawListeningProcess, dockerPortMap: [UInt16: [DockerPortBinding]] = [:]) -> ResolvedProcessItem {
        let cmdLine = formatCommandLine(raw.arguments, fallback: raw.executablePath.isEmpty ? raw.processName : raw.executablePath)
        let lowerProc = raw.processName.lowercased()
        let execBase = raw.executablePath.isEmpty ? raw.processName : URL(fileURLWithPath: raw.executablePath).lastPathComponent
        let lowerExecBase = execBase.lowercased()

        // Match Docker / OrbStack / Colima container port bindings if mapped
        let matchedDocker: [DockerPortBinding] = {
            guard !dockerPortMap.isEmpty else { return [] }
            let isContainerHost = lowerProc.contains("docker") || lowerProc.contains("orbstack")
                || lowerProc.contains("colima") || lowerProc.contains("limactl")
                || raw.executablePath.lowercased().contains("orbstack")
                || raw.executablePath.lowercased().contains("docker")
            guard isContainerHost else { return [] }
            var unique: [DockerPortBinding] = []
            var seen = Set<DockerPortBinding>()
            for ep in raw.endpoints {
                for b in dockerPortMap[ep.port] ?? [] {
                    if seen.insert(b).inserted {
                        unique.append(b)
                    }
                }
            }
            return unique
        }()

        // 1. Check if macOS system process
        if isSystemProcess(raw) {
            let appBundle = enclosingAppBundle(for: raw.executablePath)
            let name = appBundle?.displayName ?? raw.processName
            return ResolvedProcessItem(
                id: "\(raw.pid)",
                pid: raw.pid,
                ppid: raw.ppid,
                category: .system,
                displayName: name,
                subtitle: "\(raw.processName) · PID \(raw.pid)",
                runtimeTag: "系统",
                frameworkTag: nil,
                packageName: nil,
                packageVersion: nil,
                packageDescription: nil,
                projectRoot: nil,
                scriptPath: nil,
                currentDirectory: raw.currentDirectory,
                executablePath: raw.executablePath,
                commandLine: cmdLine,
                processName: raw.processName,
                parentChain: raw.parentChain,
                startTime: raw.startTime,
                residentMemoryBytes: raw.residentMemoryBytes,
                endpoints: raw.endpoints,
                activeConnectionsByPort: raw.activeConnectionsByPort,
                dockerBindings: [],
                iconPath: appBundle?.bundlePath ?? raw.executablePath,
                isSystemProtected: true
            )
        }

        // 1b. If matched to running Docker/OrbStack containers, elevate directly into readable container service!
        if !matchedDocker.isEmpty {
            let uniqueContainers = Array(Set(matchedDocker.map { $0.containerName })).sorted()
            let title: String
            let subtitle: String
            if uniqueContainers.count == 1, let first = matchedDocker.first {
                title = first.containerName
                subtitle = "\(first.image) · \(raw.processName) · PID \(raw.pid)"
            } else {
                title = "\(uniqueContainers.first ?? "Docker") +\(uniqueContainers.count - 1)"
                subtitle = uniqueContainers.joined(separator: ", ") + " · PID \(raw.pid)"
            }
            let appBundle = enclosingAppBundle(for: raw.executablePath)
            return ResolvedProcessItem(
                id: "\(raw.pid)",
                pid: raw.pid,
                ppid: raw.ppid,
                category: .devService,
                displayName: title,
                subtitle: subtitle,
                runtimeTag: "Docker",
                frameworkTag: matchedDocker.count == 1 ? matchedDocker.first?.image.split(separator: ":").first.map(String.init) : nil,
                packageName: nil,
                packageVersion: nil,
                packageDescription: nil,
                projectRoot: nil,
                scriptPath: nil,
                currentDirectory: raw.currentDirectory,
                executablePath: raw.executablePath,
                commandLine: cmdLine,
                processName: raw.processName,
                parentChain: raw.parentChain,
                startTime: raw.startTime,
                residentMemoryBytes: raw.residentMemoryBytes,
                endpoints: raw.endpoints,
                activeConnectionsByPort: raw.activeConnectionsByPort,
                dockerBindings: matchedDocker,
                iconPath: appBundle?.bundlePath,
                isSystemProtected: false
            )
        }

        // 2. Check script runtimes (Node / Bun / Deno / Python / Java / Ruby / PHP)
        let matchedRuntime = scriptRuntimes[lowerProc]
            ?? scriptRuntimes[lowerExecBase]
            ?? (lowerExecBase.hasPrefix("python") ? "Python" : nil)
            ?? (lowerExecBase.hasSuffix("-bun") ? "Bun" : nil)
            ?? (lowerExecBase.hasSuffix("-node") ? "Node" : nil)

        if let runtimeTag = matchedRuntime {
            return resolveScriptRuntime(raw, runtimeTag: runtimeTag, commandLine: cmdLine)
        }

        // 3. Check known developer services & infrastructure binaries
        if let known = knownServices[raw.processName] ?? knownServices[lowerProc] ?? knownServices[lowerExecBase] {
            let cwdProject = findProjectRootName(from: raw.currentDirectory)
            let title = cwdProject != nil && ["esbuild", "hugo", "vite", "storybook"].contains(lowerExecBase)
                ? "\(cwdProject!) (\(known.name))"
                : known.name
            let subtitle = buildSubtitle(
                base: raw.processName,
                pid: raw.pid,
                memory: raw.residentMemoryBytes,
                parentChain: raw.parentChain,
                extra: cwdProject
            )
            let appBundle = enclosingAppBundle(for: raw.executablePath)
            return ResolvedProcessItem(
                id: "\(raw.pid)",
                pid: raw.pid,
                ppid: raw.ppid,
                category: .devService,
                displayName: title,
                subtitle: subtitle,
                runtimeTag: known.tag,
                frameworkTag: nil,
                packageName: nil,
                packageVersion: nil,
                packageDescription: nil,
                projectRoot: cwdProject != nil ? raw.currentDirectory : nil,
                scriptPath: nil,
                currentDirectory: raw.currentDirectory,
                executablePath: raw.executablePath,
                commandLine: cmdLine,
                processName: raw.processName,
                parentChain: raw.parentChain,
                startTime: raw.startTime,
                residentMemoryBytes: raw.residentMemoryBytes,
                endpoints: raw.endpoints,
                activeConnectionsByPort: raw.activeConnectionsByPort,
                dockerBindings: [],
                iconPath: appBundle?.bundlePath,
                isSystemProtected: false
            )
        }

        // 4. Check owning .app bundle (GUI macOS apps like Antigravity, Raycast, Spotify, Electron apps)
        if let appBundle = enclosingAppBundle(for: raw.executablePath) {
            let isHelper = raw.processName.lowercased().contains("helper")
                || raw.executablePath.lowercased().contains("helper")
                || raw.processName != appBundle.displayName
            let helperContext = isHelper ? extractHelperContext(raw) : nil
            let subtitle: String = {
                var parts: [String] = []
                if isHelper { parts.append(raw.processName) }
                if let helperContext { parts.append(helperContext) }
                parts.append("PID \(raw.pid)")
                return parts.joined(separator: " · ")
            }()
            return ResolvedProcessItem(
                id: "\(raw.pid)",
                pid: raw.pid,
                ppid: raw.ppid,
                category: .app,
                displayName: appBundle.displayName,
                subtitle: subtitle,
                runtimeTag: nil,
                frameworkTag: nil,
                packageName: nil,
                packageVersion: nil,
                packageDescription: nil,
                projectRoot: nil,
                scriptPath: nil,
                currentDirectory: raw.currentDirectory,
                executablePath: raw.executablePath,
                commandLine: cmdLine,
                processName: raw.processName,
                parentChain: raw.parentChain,
                startTime: raw.startTime,
                residentMemoryBytes: raw.residentMemoryBytes,
                endpoints: raw.endpoints,
                activeConnectionsByPort: raw.activeConnectionsByPort,
                dockerBindings: [],
                iconPath: appBundle.bundlePath,
                isSystemProtected: false
            )
        }

        // 5. Compiled project binaries (Go, Rust, Swift, C++) or other CLI servers
        let projectMeta = findGenericProject(from: raw.currentDirectory)
            ?? findGenericProject(from: URL(fileURLWithPath: raw.executablePath).deletingLastPathComponent().path)

        let inferredRuntime = inferCompiledRuntime(execPath: raw.executablePath, projectRoot: projectMeta?.rootPath)
        let title = projectMeta?.name ?? raw.processName
        let subtitle = buildSubtitle(
            base: raw.processName,
            pid: raw.pid,
            memory: raw.residentMemoryBytes,
            parentChain: raw.parentChain,
            extra: raw.arguments.count > 1 ? compactArgsSummary(raw.arguments) : nil
        )

        return ResolvedProcessItem(
            id: "\(raw.pid)",
            pid: raw.pid,
            ppid: raw.ppid,
            category: .devService,
            displayName: title,
            subtitle: subtitle,
            runtimeTag: inferredRuntime,
            frameworkTag: nil,
            packageName: projectMeta?.name,
            packageVersion: nil,
            packageDescription: nil,
            projectRoot: projectMeta?.rootPath,
            scriptPath: nil,
            currentDirectory: raw.currentDirectory,
            executablePath: raw.executablePath,
            commandLine: cmdLine,
            processName: raw.processName,
            parentChain: raw.parentChain,
            startTime: raw.startTime,
            residentMemoryBytes: raw.residentMemoryBytes,
            endpoints: raw.endpoints,
            activeConnectionsByPort: raw.activeConnectionsByPort,
            dockerBindings: [],
            iconPath: nil,
            isSystemProtected: false
        )
    }

    // MARK: - Deep Script Runtime Resolver (Node / Python / Bun / Deno / Java / etc.)

    private func resolveScriptRuntime(
        _ raw: RawListeningProcess,
        runtimeTag: String,
        commandLine: String
    ) -> ResolvedProcessItem {
        let customTitle = extractCustomProcessTitle(raw)
        let scriptPath = extractEntryScriptPath(arguments: raw.arguments, cwd: raw.currentDirectory, runtime: runtimeTag)
        let pythonModule = runtimeTag == "Python" ? extractPythonModule(arguments: raw.arguments) : nil
        let javaTarget = runtimeTag == "Java" ? extractJavaTarget(arguments: raw.arguments) : nil

        // Search package.json from BOTH cwd AND scriptPath (solves cwd == $HOME or /!)
        let cwdPackage = findPackageJSON(startingAt: raw.currentDirectory)
        let scriptPackage: PackageMeta? = {
            guard let scriptPath else { return nil }
            let dir = URL(fileURLWithPath: scriptPath).deletingLastPathComponent().path
            return findPackageJSON(startingAt: dir)
        }()

        // Also detect scoped/unscoped npm package inside node_modules if script runs from global/npx cache
        let nodeModulePkgName = scriptPath.flatMap { extractNodeModulesPackageName(from: $0) }

        // Check generic project markers (.git, pyproject.toml, etc.)
        let cwdProject = findGenericProject(from: raw.currentDirectory)
        let scriptProject = scriptPath.flatMap {
            findGenericProject(from: URL(fileURLWithPath: $0).deletingLastPathComponent().path)
        }

        // Detect framework from argv + package.json
        let frameworkTag = detectFramework(
            arguments: raw.arguments,
            scriptPath: scriptPath,
            packageMeta: cwdPackage ?? scriptPackage
        )

        // Pick best package metadata: prefer user project package over generic node_modules,
        // unless cwd has no package (e.g. global tool / MCP server / daemon), then scriptPackage wins!
        let chosenPackage = cwdPackage ?? scriptPackage
        let chosenProjectRoot = chosenPackage?.rootPath ?? cwdProject?.rootPath ?? scriptProject?.rootPath

        // Determine clearest human-readable displayName!
        let displayName: String = {
            // 1. Custom process.title (e.g. Node apps setting process.title = "Paseo Daemon")
            if let customTitle {
                return customTitle
            }
            if let pkg = cwdPackage {
                return cleanPackageTitle(pkg.name)
            }
            if let pkg = scriptPackage {
                return cleanPackageTitle(pkg.name)
            }
            if let npmPkg = nodeModulePkgName {
                return cleanPackageTitle(npmPkg)
            }
            if let pythonModule {
                return pythonModule
            }
            if let javaTarget {
                return javaTarget
            }
            if let scriptPath {
                return meaningfulScriptName(for: scriptPath)
            }
            if let proj = cwdProject ?? scriptProject {
                return proj.name
            }
            if let inlineHint = extractInlineEvalHint(arguments: raw.arguments) {
                return inlineHint
            }
            // Fallback: check meaningful parent app (e.g. Antigravity, Cursor, VS Code)
            if let parentApp = meaningfulParentName(from: raw.parentChain) {
                return "\(parentApp) (\(runtimeTag))"
            }
            return "\(runtimeTag) 服务"
        }()

        // Build informative subtitle showing runtime + script/entry + PID + parent hint
        var detailParts: [String] = []
        if customTitle != nil {
            detailParts.append(raw.processName)
        }
        if let scriptPath {
            let shortScript = shortScriptDisplay(scriptPath, relativeTo: chosenProjectRoot ?? raw.currentDirectory)
            if !shortScript.isEmpty && shortScript.lowercased() != displayName.lowercased() {
                detailParts.append(shortScript)
            }
        } else if let pythonModule, pythonModule != displayName {
            detailParts.append(pythonModule)
        } else if let javaTarget, javaTarget != displayName {
            detailParts.append(javaTarget)
        } else if let summary = compactArgsSummary(raw.arguments), !summary.isEmpty {
            detailParts.append(summary)
        }

        detailParts.append("PID \(raw.pid)")

        if let parentApp = meaningfulParentName(from: raw.parentChain),
           !displayName.localizedCaseInsensitiveContains(parentApp) {
            detailParts.append("← \(parentApp)")
        }

        let subtitle = detailParts.joined(separator: " · ")

        // Check if parent app gives us a nice icon if inside an app bundle
        let appBundleIcon = enclosingAppBundle(for: raw.executablePath)?.bundlePath

        return ResolvedProcessItem(
            id: "\(raw.pid)",
            pid: raw.pid,
            ppid: raw.ppid,
            category: .devService,
            displayName: displayName,
            subtitle: subtitle,
            runtimeTag: runtimeTag,
            frameworkTag: frameworkTag,
            packageName: chosenPackage?.name ?? nodeModulePkgName,
            packageVersion: chosenPackage?.version,
            packageDescription: chosenPackage?.description,
            projectRoot: chosenProjectRoot,
            scriptPath: scriptPath,
            currentDirectory: raw.currentDirectory,
            executablePath: raw.executablePath,
            commandLine: commandLine,
            processName: raw.processName,
            parentChain: raw.parentChain,
            startTime: raw.startTime,
            residentMemoryBytes: raw.residentMemoryBytes,
            endpoints: raw.endpoints,
            activeConnectionsByPort: raw.activeConnectionsByPort,
            dockerBindings: [],
            iconPath: appBundleIcon,
            isSystemProtected: false
        )
    }

    // MARK: - Argument & Path Extraction

    /// Detects Node/Bun/Python processes that explicitly set `process.title` (e.g. "Paseo Daemon").
    private func extractCustomProcessTitle(_ raw: RawListeningProcess) -> String? {
        guard let first = raw.arguments.first?.trimmingCharacters(in: .whitespacesAndNewlines),
              !first.isEmpty else { return nil }
        // If argv[0] is a filesystem path, it's a normal binary invocation, not a custom title
        if first.contains("/") { return nil }
        let lower = first.lowercased()
        let execBase = URL(fileURLWithPath: raw.executablePath).lastPathComponent.lowercased()
        if lower == raw.processName.lowercased() || lower == execBase { return nil }
        if scriptRuntimes[lower] != nil { return nil }
        return first
    }

    /// Extracts meaningful sidecar/directory context for .app Helper processes.
    private func extractHelperContext(_ raw: RawListeningProcess) -> String? {
        if !raw.currentDirectory.isEmpty && !isTooGenericDirectory(raw.currentDirectory) {
            let url = URL(fileURLWithPath: raw.currentDirectory)
            let last = url.lastPathComponent
            if last == "daemon" || last == "server" || last == "sidecar" {
                let parent = url.deletingLastPathComponent().lastPathComponent
                if parent == "sidecars" {
                    let grand = url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
                    if !grand.isEmpty { return "\(grand)/\(last)" }
                } else if !parent.isEmpty {
                    return "\(parent)/\(last)"
                }
            }
            return last
        }
        return nil
    }

    private func extractEntryScriptPath(arguments: [String], cwd: String, runtime: String) -> String? {
        guard arguments.count > 1 else { return nil }

        let flagsTakingValue: Set<String> = [
            "-r", "--require", "--import", "--loader", "--experimental-loader", "--preload",
            "-e", "--eval", "-p", "--print", "-c", "-m", "--env-file",
            "--max-old-space-size", "--inspect", "--inspect-brk", "-cp", "-classpath", "-jar"
        ]
        let subcommandsToSkip: Set<String> = ["run", "exec", "x", "dev", "start", "serve"]

        var skipNext = false
        for rawArg in arguments.dropFirst() {
            if skipNext {
                skipNext = false
                continue
            }
            if rawArg.isEmpty || rawArg == "--" { continue }

            if rawArg.hasPrefix("-") {
                if flagsTakingValue.contains(rawArg) && !rawArg.contains("=") {
                    skipNext = true
                }
                continue
            }

            if subcommandsToSkip.contains(rawArg.lowercased()) {
                continue
            }

            // Candidate script/file argument
            let expanded: String
            if rawArg.hasPrefix("/") {
                expanded = rawArg
            } else if rawArg.hasPrefix("~/") {
                expanded = (homeDir as NSString).appendingPathComponent(String(rawArg.dropFirst(2)))
            } else if !cwd.isEmpty {
                expanded = URL(fileURLWithPath: cwd).appendingPathComponent(rawArg).standardizedFileURL.path
            } else {
                expanded = rawArg
            }

            if FileManager.default.fileExists(atPath: expanded) {
                return URL(fileURLWithPath: expanded).resolvingSymlinksInPath().path
            }

            // Even if file check fails (e.g. deleted temp script or relative), if it looks like a script path return it
            let ext = URL(fileURLWithPath: rawArg).pathExtension.lowercased()
            let knownScriptExts: Set<String> = ["js", "mjs", "cjs", "ts", "mts", "cts", "jsx", "tsx", "py", "rb", "php", "jar"]
            if knownScriptExts.contains(ext) || rawArg.contains("/") {
                return expanded
            }
        }

        // Special case: Java -jar <path.jar>
        if runtime == "Java", let jarIdx = arguments.firstIndex(of: "-jar"), jarIdx + 1 < arguments.count {
            let jarArg = arguments[jarIdx + 1]
            if jarArg.hasPrefix("/") { return jarArg }
            if !cwd.isEmpty {
                return URL(fileURLWithPath: cwd).appendingPathComponent(jarArg).standardizedFileURL.path
            }
            return jarArg
        }

        return nil
    }

    private func extractPythonModule(arguments: [String]) -> String? {
        if let mIdx = arguments.firstIndex(of: "-m"), mIdx + 1 < arguments.count {
            let mod = arguments[mIdx + 1]
            if mIdx + 2 < arguments.count && (mod == "uvicorn" || mod == "gunicorn") {
                return "\(mod) \(arguments[mIdx + 2])"
            }
            return mod
        }
        // Check uvicorn / gunicorn / flask / fastapi / streamlit / jupyter / gradio in args
        for (i, arg) in arguments.enumerated() where i > 0 {
            let base = URL(fileURLWithPath: arg).lastPathComponent
            if ["uvicorn", "gunicorn", "flask", "fastapi", "streamlit", "jupyter-lab", "jupyter-notebook", "gradio", "celery", "ray"].contains(base) {
                if i + 1 < arguments.count && !arguments[i + 1].hasPrefix("-") {
                    return "\(base) \(arguments[i + 1])"
                }
                return base
            }
        }
        return nil
    }

    private func extractJavaTarget(arguments: [String]) -> String? {
        if let jarIdx = arguments.firstIndex(of: "-jar"), jarIdx + 1 < arguments.count {
            return URL(fileURLWithPath: arguments[jarIdx + 1]).lastPathComponent
        }
        for arg in arguments.dropFirst().reversed() {
            if !arg.hasPrefix("-") && arg.contains(".") && !arg.contains("/") {
                return arg.components(separatedBy: ".").last ?? arg
            }
        }
        return nil
    }

    private func extractInlineEvalHint(arguments: [String]) -> String? {
        for flag in ["-e", "--eval", "-c"] {
            if let idx = arguments.firstIndex(of: flag), idx + 1 < arguments.count {
                let snippet = arguments[idx + 1]
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !snippet.isEmpty {
                    let short = snippet.count > 34 ? String(snippet.prefix(34)) + "…" : snippet
                    return "inline: \(short)"
                }
            }
        }
        return nil
    }

    // MARK: - Package & Project Root Lookup

    private func isTooGenericDirectory(_ path: String) -> Bool {
        let std = URL(fileURLWithPath: path).standardizedFileURL.path
        if std.isEmpty || std == "/" || std == homeDir || std == "/tmp" || std == "/private/tmp" || std == "/usr" || std == "/var" || std == "/opt" {
            return true
        }
        // Avoid blocking on mounted network volumes / FUSE shares during background scanning
        if std.hasPrefix("/Volumes/") || std.hasPrefix("/Network/") {
            return true
        }
        return false
    }

    private func findPackageJSON(startingAt startPath: String) -> PackageMeta? {
        guard !startPath.isEmpty, !isTooGenericDirectory(startPath) else { return nil }

        var currentURL = URL(fileURLWithPath: startPath).standardizedFileURL
        let fm = FileManager.default

        for _ in 0..<8 {
            let currentPath = currentURL.path
            if isTooGenericDirectory(currentPath) { break }

            let pkgURL = currentURL.appendingPathComponent("package.json")
            if fm.fileExists(atPath: pkgURL.path),
               let attrs = try? fm.attributesOfItem(atPath: pkgURL.path),
               let fileSize = (attrs[.size] as? NSNumber)?.uint64Value,
               fileSize > 0 && fileSize <= 512 * 1024,
               let data = try? Data(contentsOf: pkgURL),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let rawName = (json["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let version = json["version"] as? String
                let desc = json["description"] as? String
                let framework = detectFrameworkFromPackageJSON(json)
                let resolvedName = (rawName?.isEmpty == false) ? rawName! : currentURL.lastPathComponent
                return PackageMeta(
                    name: resolvedName,
                    version: version,
                    description: desc,
                    framework: framework,
                    rootPath: currentPath
                )
            }

            let parent = currentURL.deletingLastPathComponent()
            if parent.path == currentPath { break }
            currentURL = parent
        }
        return nil
    }

    private func extractNodeModulesPackageName(from path: String) -> String? {
        let components = path.split(separator: "/").map(String.init)
        guard let lastIdx = components.lastIndex(of: "node_modules"), lastIdx + 1 < components.count else {
            return nil
        }
        let next = components[lastIdx + 1]
        if next == ".bin", lastIdx + 2 < components.count {
            return components[lastIdx + 2]
        }
        if next.hasPrefix("@"), lastIdx + 2 < components.count {
            return "\(next)/\(components[lastIdx + 2])"
        }
        if next.hasPrefix(".") { return nil }
        return next
    }

    private func findGenericProject(from startPath: String) -> (name: String, rootPath: String)? {
        guard !startPath.isEmpty, !isTooGenericDirectory(startPath) else { return nil }
        let markers = ["pyproject.toml", "Cargo.toml", "go.mod", "Package.swift", "pom.xml", "build.gradle", "Gemfile", "composer.json", ".git"]
        var currentURL = URL(fileURLWithPath: startPath).standardizedFileURL
        let fm = FileManager.default

        for _ in 0..<6 {
            let path = currentURL.path
            if isTooGenericDirectory(path) { break }
            for marker in markers {
                if fm.fileExists(atPath: currentURL.appendingPathComponent(marker).path) {
                    return (currentURL.lastPathComponent, path)
                }
            }
            let parent = currentURL.deletingLastPathComponent()
            if parent.path == path { break }
            currentURL = parent
        }
        return nil
    }

    private func findProjectRootName(from path: String) -> String? {
        findPackageJSON(startingAt: path)?.name ?? findGenericProject(from: path)?.name
    }

    // MARK: - Framework & App Detection

    private func detectFramework(arguments: [String], scriptPath: String?, packageMeta: PackageMeta?) -> String? {
        let joined = (arguments.joined(separator: " ") + " " + (scriptPath ?? "")).lowercased()

        let argPatterns: [(String, String)] = [
            ("next-server", "Next.js"),
            ("/next", "Next.js"),
            ("vite", "Vite"),
            ("nuxt", "Nuxt"),
            ("astro", "Astro"),
            ("remix", "Remix"),
            ("svelte", "Svelte"),
            ("webpack", "Webpack"),
            ("turbopack", "Turbopack"),
            ("storybook", "Storybook"),
            ("nestjs", "NestJS"),
            ("modelcontextprotocol", "MCP"),
            ("mcp-server", "MCP"),
            ("mcp", "MCP"),
            ("pm2", "PM2"),
            ("nodemon", "Nodemon"),
            ("uvicorn", "FastAPI/ASGI"),
            ("gunicorn", "WSGI"),
            ("django", "Django"),
            ("manage.py", "Django"),
            ("flask", "Flask"),
            ("streamlit", "Streamlit"),
            ("gradio", "Gradio"),
            ("jupyter", "Jupyter"),
            ("playwright", "Playwright"),
            ("prisma", "Prisma")
        ]

        for (needle, label) in argPatterns {
            if joined.contains(needle) {
                return label
            }
        }
        return packageMeta?.framework
    }

    private func detectFrameworkFromPackageJSON(_ json: [String: Any]) -> String? {
        var allDeps = Set<String>()
        if let deps = json["dependencies"] as? [String: Any] {
            allDeps.formUnion(deps.keys)
        }
        if let devDeps = json["devDependencies"] as? [String: Any] {
            allDeps.formUnion(devDeps.keys)
        }

        let priority: [(String, String)] = [
            ("next", "Next.js"),
            ("nuxt", "Nuxt"),
            ("astro", "Astro"),
            ("@sveltejs/kit", "SvelteKit"),
            ("@nestjs/core", "NestJS"),
            ("@modelcontextprotocol/sdk", "MCP"),
            ("vite", "Vite"),
            ("express", "Express"),
            ("fastify", "Fastify"),
            ("hono", "Hono"),
            ("koa", "Koa"),
            ("electron", "Electron")
        ]
        for (dep, label) in priority {
            if allDeps.contains(dep) { return label }
        }
        return nil
    }

    private func enclosingAppBundle(for path: String) -> (displayName: String, bundlePath: String)? {
        guard !path.isEmpty else { return nil }
        var url = URL(fileURLWithPath: path)
        var bestAppURL: URL?

        while url.path != "/" && !url.path.isEmpty {
            if url.pathExtension == "app" {
                // Keep walking up to find outer .app (so Helper.app inside Main.app resolves to Main.app)
                bestAppURL = url
            }
            let parent = url.deletingLastPathComponent()
            if parent.path == url.path { break }
            url = parent
        }

        guard let appURL = bestAppURL else { return nil }
        let appPath = appURL.path
        if let cached = bundleNameCache.object(forKey: appPath as NSString) {
            return (cached as String, appPath)
        }

        // Read Info.plist directly instead of Bundle(url:) to avoid CoreFoundation's permanent global NSBundle cache.
        let plistURL = appURL.appendingPathComponent("Contents/Info.plist")
        let plist = NSDictionary(contentsOf: plistURL)
        let displayName = (plist?["CFBundleDisplayName"] as? String)
            ?? (plist?["CFBundleName"] as? String)
            ?? appURL.deletingPathExtension().lastPathComponent
        bundleNameCache.setObject(displayName as NSString, forKey: appPath as NSString)
        return (displayName, appPath)
    }

    private func isSystemProcess(_ raw: RawListeningProcess) -> Bool {
        if systemProcessNames.contains(raw.processName) { return true }
        if raw.executablePath.hasPrefix("/System/Library/") || raw.executablePath.hasPrefix("/usr/libexec/") || raw.executablePath.hasPrefix("/usr/sbin/") {
            return true
        }
        return false
    }

    private func inferCompiledRuntime(execPath: String, projectRoot: String?) -> String? {
        let lower = execPath.lowercased()
        if lower.contains("/.cargo/") || lower.contains("/target/debug/") || lower.contains("/target/release/") {
            return "Rust"
        }
        if lower.contains("/go/bin/") || lower.contains("go-build") {
            return "Go"
        }
        if let root = projectRoot {
            let fm = FileManager.default
            if fm.fileExists(atPath: (root as NSString).appendingPathComponent("go.mod")) { return "Go" }
            if fm.fileExists(atPath: (root as NSString).appendingPathComponent("Cargo.toml")) { return "Rust" }
            if fm.fileExists(atPath: (root as NSString).appendingPathComponent("Package.swift")) { return "Swift" }
        }
        return "服务"
    }

    // MARK: - Formatting helpers

    private func cleanPackageTitle(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func meaningfulScriptName(for scriptPath: String) -> String {
        let url = URL(fileURLWithPath: scriptPath)
        let file = url.lastPathComponent
        let genericFiles: Set<String> = ["index.js", "index.mjs", "index.cjs", "index.ts", "main.js", "main.mjs", "main.ts", "server.js", "server.mjs", "server.ts", "cli.js", "cli.mjs", "app.js", "app.py", "main.py", "run.py"]
        if genericFiles.contains(file.lowercased()) {
            var parent = url.deletingLastPathComponent()
            if ["dist", "build", "lib", "src", "bin", "out"].contains(parent.lastPathComponent.lowercased()) {
                parent = parent.deletingLastPathComponent()
            }
            let folder = parent.lastPathComponent
            if !folder.isEmpty && folder != "/" {
                return "\(folder)/\(file)"
            }
        }
        return file
    }

    private func shortScriptDisplay(_ scriptPath: String, relativeTo root: String) -> String {
        if !root.isEmpty && scriptPath.hasPrefix(root + "/") {
            return String(scriptPath.dropFirst(root.count + 1))
        }
        if scriptPath.hasPrefix(homeDir + "/") {
            let rel = "~/" + String(scriptPath.dropFirst(homeDir.count + 1))
            if rel.count <= 42 { return rel }
        }
        let url = URL(fileURLWithPath: scriptPath)
        let parent = url.deletingLastPathComponent().lastPathComponent
        let file = url.lastPathComponent
        if !parent.isEmpty && parent != "/" {
            return "\(parent)/\(file)"
        }
        return file
    }

    private func meaningfulParentName(from chain: [ParentProcessInfo]) -> String? {
        let ignored: Set<String> = ["launchd", "zsh", "bash", "sh", "fish", "login", "tmux", "screen", "env", "npm", "pnpm", "yarn", "npx", "node"]
        for parent in chain {
            let lower = parent.name.lowercased()
            if !ignored.contains(lower) {
                return parent.name
            }
        }
        return nil
    }

    private func compactArgsSummary(_ args: [String]) -> String? {
        guard args.count > 1 else { return nil }
        let joined = args.dropFirst().prefix(4).joined(separator: " ")
        if joined.count > 36 {
            return String(joined.prefix(36)) + "…"
        }
        return joined
    }

    private func buildSubtitle(base: String, pid: pid_t, memory: UInt64, parentChain: [ParentProcessInfo], extra: String?) -> String {
        var parts: [String] = []
        if let extra, !extra.isEmpty {
            parts.append(extra)
        } else {
            parts.append(base)
        }
        parts.append("PID \(pid)")
        if let parent = meaningfulParentName(from: parentChain) {
            parts.append("← \(parent)")
        }
        return parts.joined(separator: " · ")
    }

    private func formatCommandLine(_ args: [String], fallback: String) -> String {
        guard !args.isEmpty else { return fallback }
        return args.map { arg in
            if arg.contains(" ") || arg.contains("\"") {
                return "\"\(arg.replacingOccurrences(of: "\"", with: "\\\""))\""
            }
            return arg
        }.joined(separator: " ")
    }
}
