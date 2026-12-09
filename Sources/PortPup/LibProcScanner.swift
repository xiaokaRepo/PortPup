import Darwin
import Foundation

final class LibProcScanner {
    static let shared = LibProcScanner()

    private init() {}

    func scanListeningProcesses() -> [RawListeningProcess] {
        let pids = listAllPIDs()
        guard !pids.isEmpty else { return [] }

        var results: [RawListeningProcess] = []
        results.reserveCapacity(32)

        // Reuse a single FD scratch buffer across all PIDs to avoid thousands of short-lived heap allocations.
        var fdScratch: [proc_fdinfo] = []
        fdScratch.reserveCapacity(128)

        for pid in pids where pid > 0 {
            autoreleasepool {
                let (endpoints, establishedByPort) = listeningTCPEndpoints(for: pid, scratch: &fdScratch)
                guard !endpoints.isEmpty else { return }

                var bsdInfo = proc_bsdinfo()
                let bsdSize = MemoryLayout<proc_bsdinfo>.stride
                let bsdRet = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsdInfo, Int32(bsdSize))
                guard bsdRet == bsdSize else { return }

                let commName = extractCString(from: bsdInfo.pbi_name)
                let fallbackComm = extractCString(from: bsdInfo.pbi_comm)
                let execPath = executablePath(for: pid)
                let execBase = execPath.isEmpty ? "" : (execPath as NSString).lastPathComponent
                let processName = !commName.isEmpty ? commName : (!fallbackComm.isEmpty ? fallbackComm : execBase)

                let cwd = currentDirectory(for: pid)
                let args = commandArguments(for: pid)
                let rss = residentMemory(for: pid)
                let startDate: Date? = bsdInfo.pbi_start_tvsec > 0
                    ? Date(timeIntervalSince1970: TimeInterval(bsdInfo.pbi_start_tvsec))
                    : nil

                let parentChain = buildParentChain(startingAt: pid_t(bsdInfo.pbi_ppid))
                let sortedEndpoints = deduplicateAndSort(endpoints)

                let listeningPorts = Set(sortedEndpoints.map { $0.port })
                let filteredEstablished = establishedByPort.filter { listeningPorts.contains($0.key) }

                results.append(
                    RawListeningProcess(
                        pid: pid,
                        ppid: pid_t(bsdInfo.pbi_ppid),
                        uid: bsdInfo.pbi_uid,
                        processName: processName,
                        executablePath: execPath,
                        currentDirectory: cwd,
                        arguments: args,
                        startTime: startDate,
                        residentMemoryBytes: rss,
                        endpoints: sortedEndpoints,
                        activeConnectionsByPort: filteredEstablished,
                        parentChain: parentChain
                    )
                )
            }
        }

        return results
    }

    func verifyProcessExists(pid: pid_t, expectedStartTime: Date?) -> Bool {
        var bsdInfo = proc_bsdinfo()
        let bsdSize = MemoryLayout<proc_bsdinfo>.stride
        let ret = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsdInfo, Int32(bsdSize))
        guard ret == bsdSize else { return false }
        if let expectedStartTime, bsdInfo.pbi_start_tvsec > 0 {
            let actual = TimeInterval(bsdInfo.pbi_start_tvsec)
            if abs(actual - expectedStartTime.timeIntervalSince1970) > 2.0 {
                return false
            }
        }
        return true
    }

    /// Returns the primary active non-loopback LAN IPv4 address (e.g. 192.168.x.x) using getifaddrs.
    func localLANIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var fallbackIP: String?
        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            defer { ptr = current.pointee.ifa_next }
            guard let addr = current.pointee.ifa_addr else { continue }
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            guard isUp && !isLoopback && addr.pointee.sa_family == UInt8(AF_INET) else { continue }

            let name = String(cString: current.pointee.ifa_name)
            var hostBuf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let res = getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostBuf, socklen_t(hostBuf.count), nil, 0, NI_NUMERICHOST)
            guard res == 0 else { continue }
            let ip = String(cString: hostBuf)
            if ip.hasPrefix("169.254.") { continue } // Skip link-local

            if name == "en0" {
                return ip
            }
            if name.hasPrefix("en") && fallbackIP == nil {
                fallbackIP = ip
            } else if fallbackIP == nil && !name.hasPrefix("utun") && !name.hasPrefix("awdl") {
                fallbackIP = ip
            }
        }
        return fallbackIP
    }

    // MARK: - libproc helpers

    private func listAllPIDs() -> [pid_t] {
        // IMPORTANT: proc_listpids returns BYTES (unlike proc_listallpids which returns PID count!).
        let pidStride = MemoryLayout<pid_t>.stride
        let estimatedBytes = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard estimatedBytes > 0 else { return [] }

        // Add generous slack so processes spawned right between size check and fetch are never truncated.
        let capacity = (Int(estimatedBytes) / pidStride) + 256
        var pids = [pid_t](repeating: 0, count: capacity)
        let bytesFilled = pids.withUnsafeMutableBytes { buf -> Int32 in
            proc_listpids(UInt32(PROC_ALL_PIDS), 0, buf.baseAddress, Int32(buf.count))
        }
        guard bytesFilled > 0 else { return [] }

        let actualCount = min(capacity, Int(bytesFilled) / pidStride)
        return Array(pids.prefix(actualCount))
    }

    private func listeningTCPEndpoints(for pid: pid_t, scratch: inout [proc_fdinfo]) -> ([ListeningEndpoint], [UInt16: Int]) {
        let bufferSize = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bufferSize > 0 else { return ([], [:]) }

        let fdStride = MemoryLayout<proc_fdinfo>.stride
        let neededCount = (Int(bufferSize) / fdStride) + 32
        if scratch.count < neededCount {
            scratch = [proc_fdinfo](repeating: proc_fdinfo(), count: neededCount)
        }

        let actualBytes = scratch.withUnsafeMutableBytes { buf -> Int32 in
            let byteCap = min(buf.count, neededCount * fdStride)
            return proc_pidinfo(pid, PROC_PIDLISTFDS, 0, buf.baseAddress, Int32(byteCap))
        }
        guard actualBytes > 0 else { return ([], [:]) }

        let fdCount = min(neededCount, Int(actualBytes) / fdStride)
        var endpoints: [ListeningEndpoint] = []
        var establishedByPort: [UInt16: Int] = [:]

        for i in 0..<fdCount {
            let fdInfo = scratch[i]
            guard fdInfo.proc_fdtype == PROX_FDTYPE_SOCKET else { continue }

            var sockInfo = socket_fdinfo()
            let sockSize = Int32(MemoryLayout<socket_fdinfo>.stride)
            let ret = proc_pidfdinfo(pid, fdInfo.proc_fd, PROC_PIDFDSOCKETINFO, &sockInfo, sockSize)
            guard ret == sockSize else { continue }

            guard sockInfo.psi.soi_kind == SOCKINFO_TCP else { continue }
            let tcp = sockInfo.psi.soi_proto.pri_tcp
            let ini = tcp.tcpsi_ini
            let rawPort = UInt16(truncatingIfNeeded: ini.insi_lport)
            let port = UInt16(bigEndian: rawPort)
            guard port > 0 else { continue }

            if tcp.tcpsi_state == TSI_S_ESTABLISHED {
                establishedByPort[port, default: 0] += 1
                continue
            }

            guard tcp.tcpsi_state == TSI_S_LISTEN else { continue }

            let isIPv6 = (ini.insi_vflag & UInt8(INI_IPV6)) != 0
            let rawAddress = formatAddress(ini: ini, isIPv6: isIPv6)
            let normalized = normalizeAddress(rawAddress, isIPv6: isIPv6)

            endpoints.append(
                ListeningEndpoint(
                    port: port,
                    address: normalized.address,
                    isIPv6: normalized.isIPv6,
                    isLANExposed: normalized.isLAN
                )
            )
        }

        return (endpoints, establishedByPort)
    }

    private func formatAddress(ini: in_sockinfo, isIPv6: Bool) -> String {
        if isIPv6 {
            var addr6 = ini.insi_laddr.ina_6
            var buf = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            if inet_ntop(AF_INET6, &addr6, &buf, socklen_t(INET6_ADDRSTRLEN)) != nil {
                return String(cString: buf)
            }
            return "::"
        } else {
            var addr4 = ini.insi_laddr.ina_46.i46a_addr4
            var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            if inet_ntop(AF_INET, &addr4, &buf, socklen_t(INET_ADDRSTRLEN)) != nil {
                return String(cString: buf)
            }
            return "0.0.0.0"
        }
    }

    private func normalizeAddress(_ raw: String, isIPv6: Bool) -> (address: String, isIPv6: Bool, isLAN: Bool) {
        if raw.hasPrefix("::ffff:") {
            let v4 = String(raw.dropFirst("::ffff:".count))
            let isLocal = v4 == "127.0.0.1" || v4.hasPrefix("127.")
            return (v4, false, !isLocal)
        }
        if isIPv6 {
            let isLocal = raw == "::1"
            return (raw, true, !isLocal)
        } else {
            let isLocal = raw == "127.0.0.1" || raw.hasPrefix("127.")
            return (raw, false, !isLocal)
        }
    }

    private func deduplicateAndSort(_ endpoints: [ListeningEndpoint]) -> [ListeningEndpoint] {
        var unique = Set<ListeningEndpoint>()
        var result: [ListeningEndpoint] = []
        for ep in endpoints {
            if unique.insert(ep).inserted {
                result.append(ep)
            }
        }
        return result.sorted { lhs, rhs in
            if lhs.port != rhs.port { return lhs.port < rhs.port }
            if lhs.isLANExposed != rhs.isLANExposed { return lhs.isLANExposed && !rhs.isLANExposed }
            return lhs.address < rhs.address
        }
    }

    private func executablePath(for pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let ret = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard ret > 0 else { return "" }
        return String(cString: buffer)
    }

    private func currentDirectory(for pid: pid_t) -> String {
        var vnodeInfo = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.stride)
        let ret = proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &vnodeInfo, size)
        guard ret == size else { return "" }
        return extractCString(from: vnodeInfo.pvi_cdir.vip_path)
    }

    private func residentMemory(for pid: pid_t) -> UInt64 {
        var rusage = rusage_info_v4()
        let rusageRet = withUnsafeMutablePointer(to: &rusage) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { _ in
                proc_pid_rusage(pid, RUSAGE_INFO_V4, UnsafeMutableRawPointer(ptr).assumingMemoryBound(to: rusage_info_t?.self))
            }
        }
        if rusageRet == 0 && rusage.ri_phys_footprint > 0 {
            return rusage.ri_phys_footprint
        }
        var taskInfo = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.stride)
        let ret = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &taskInfo, size)
        guard ret == size else { return 0 }
        return taskInfo.pti_resident_size
    }

    private func buildParentChain(startingAt initialPPID: pid_t) -> [ParentProcessInfo] {
        var chain: [ParentProcessInfo] = []
        var current = initialPPID
        var visited = Set<pid_t>()

        while current > 0 && chain.count < 6 && !visited.contains(current) {
            visited.insert(current)
            var bsdInfo = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
            let ret = proc_pidinfo(current, PROC_PIDTBSDINFO, 0, &bsdInfo, size)
            guard ret == size else { break }

            let name = extractCString(from: bsdInfo.pbi_name)
            let comm = extractCString(from: bsdInfo.pbi_comm)
            let display = !name.isEmpty ? name : comm
            if !display.isEmpty {
                chain.append(ParentProcessInfo(pid: current, name: display))
            }
            if current == 1 { break }
            current = pid_t(bsdInfo.pbi_ppid)
        }
        return chain
    }

    private func commandArguments(for pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size: Int = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0,
              size > MemoryLayout<Int32>.size,
              size <= 512 * 1024 else {
            return []
        }

        let allocSize = size + 256
        var buffer = [UInt8](repeating: 0, count: allocSize)
        var actualSize = allocSize
        guard sysctl(&mib, UInt32(mib.count), &buffer, &actualSize, nil, 0) == 0,
              actualSize > MemoryLayout<Int32>.size else {
            return []
        }

        let argc: Int32 = buffer.withUnsafeBytes { ptr in
            ptr.load(as: Int32.self)
        }
        guard argc > 0 else { return [] }

        var idx = MemoryLayout<Int32>.size
        // Skip exec_path string
        while idx < actualSize && buffer[idx] != 0 {
            idx += 1
        }
        // Skip trailing NUL padding after exec_path
        while idx < actualSize && buffer[idx] == 0 {
            idx += 1
        }

        var args: [String] = []
        args.reserveCapacity(min(Int(argc), 32))

        for _ in 0..<argc {
            guard idx < actualSize else { break }
            let start = idx
            while idx < actualSize && buffer[idx] != 0 {
                idx += 1
            }
            if let str = String(bytes: buffer[start..<idx], encoding: .utf8), !str.isEmpty {
                args.append(str)
            }
            idx += 1 // Skip terminating NUL
        }

        return args
    }

    private func extractCString<T>(from tuple: T) -> String {
        withUnsafePointer(to: tuple) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: MemoryLayout<T>.size) { cStr in
                let maxLen = MemoryLayout<T>.size
                var len = 0
                while len < maxLen && cStr[len] != 0 {
                    len += 1
                }
                let buffer = UnsafeBufferPointer(start: cStr, count: len)
                return String(decoding: buffer.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            }
        }
    }
}
