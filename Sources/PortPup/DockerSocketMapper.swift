import Darwin
import Foundation

struct DockerPortBinding: Hashable {
    let containerName: String
    let image: String
    let publicPort: UInt16
    let privatePort: UInt16
}

/// Zero-dependency UNIX domain socket client querying Docker / OrbStack / Colima container port mappings.
final class DockerSocketMapper {
    static let shared = DockerSocketMapper()

    private let homeDir = NSHomeDirectory()
    private init() {}

    /// Fetches running container public->private port mappings keyed by host public port.
    /// Fails fast (<1ms) if no local Docker socket exists, and enforces a 350ms socket timeout.
    func fetchPortMappings() -> [UInt16: [DockerPortBinding]] {
        guard PortPupSettings.shared.enableDockerMapping else { return [:] }
        guard let socketPath = discoverActiveSocket() else { return [:] }
        guard let jsonData = queryContainersJSON(socketPath: socketPath) else { return [:] }
        guard let containers = try? JSONSerialization.jsonObject(with: jsonData) as? [[String: Any]] else {
            return [:]
        }

        var map: [UInt16: [DockerPortBinding]] = [:]
        for c in containers {
            let names = c["Names"] as? [String] ?? []
            let rawName = names.first ?? (c["Id"] as? String).map { String($0.prefix(12)) } ?? "container"
            let cleanName = rawName.hasPrefix("/") ? String(rawName.dropFirst()) : rawName
            let rawImage = (c["Image"] as? String) ?? "docker"
            let shortImage = rawImage.split(separator: "@").first.map(String.init) ?? rawImage

            guard let ports = c["Ports"] as? [[String: Any]] else { continue }
            var seenPublic = Set<UInt16>()
            for p in ports {
                guard let pubNum = p["PublicPort"] as? Int, pubNum > 0, pubNum <= 65535 else { continue }
                let pubPort = UInt16(pubNum)
                guard seenPublic.insert(pubPort).inserted else { continue }
                let privNum = (p["PrivatePort"] as? Int) ?? pubNum
                let binding = DockerPortBinding(
                    containerName: cleanName,
                    image: shortImage,
                    publicPort: pubPort,
                    privatePort: UInt16(clamping: privNum)
                )
                map[pubPort, default: []].append(binding)
            }
        }
        return map
    }

    private func discoverActiveSocket() -> String? {
        let candidates = [
            "\(homeDir)/.orbstack/run/docker.sock",
            "\(homeDir)/.docker/run/docker.sock",
            "\(homeDir)/.colima/default/docker.sock",
            "/var/run/docker.sock"
        ]
        let fm = FileManager.default
        for path in candidates where fm.fileExists(atPath: path) {
            return path
        }
        return nil
    }

    private func queryContainersJSON(socketPath: String) -> Data? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var tv = timeval(tv_sec: 0, tv_usec: 350_000)
        _ = withUnsafePointer(to: &tv) { ptr in
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, ptr, socklen_t(MemoryLayout<timeval>.stride))
        }
        _ = withUnsafePointer(to: &tv) { ptr in
            setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, ptr, socklen_t(MemoryLayout<timeval>.stride))
        }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let maxSunPath = MemoryLayout.size(ofValue: addr.sun_path)
        guard socketPath.utf8.count < maxSunPath else { return nil }

        socketPath.withCString { cStr in
            withUnsafeMutablePointer(to: &addr.sun_path) { sunPtr in
                let dst = UnsafeMutableRawPointer(sunPtr).assumingMemoryBound(to: CChar.self)
                strncpy(dst, cStr, maxSunPath - 1)
            }
        }

        let addrLen = socklen_t(MemoryLayout<sockaddr_un>.stride)
        let connRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.connect(fd, saPtr, addrLen)
            }
        }
        guard connRes == 0 else { return nil }

        // HTTP/1.0 avoids Transfer-Encoding: chunked complexity on the Docker socket
        let req = "GET /containers/json HTTP/1.0\r\nHost: localhost\r\nConnection: close\r\n\r\n"
        guard let reqData = req.data(using: .utf8) else { return nil }
        let sent = reqData.withUnsafeBytes { rawBuf in
            Darwin.send(fd, rawBuf.baseAddress, rawBuf.count, 0)
        }
        guard sent == reqData.count else { return nil }

        var responseData = Data()
        var buf = [UInt8](repeating: 0, count: 8192)
        while responseData.count < 512 * 1024 {
            let n = Darwin.recv(fd, &buf, buf.count, 0)
            if n <= 0 { break }
            responseData.append(contentsOf: buf[0..<n])
        }

        guard let headerEnd = responseData.range(of: Data("\r\n\r\n".utf8)) else {
            return nil
        }
        return responseData.subdata(in: headerEnd.upperBound..<responseData.endIndex)
    }
}
