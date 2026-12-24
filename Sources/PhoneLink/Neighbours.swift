#if os(macOS)
import Foundation

/// Devices on the Mac's own local networks that answer on port 443. Only the /24 around the Mac, only when asked to.
public enum Neighbours {
    /// Throws `Blocked` if macOS keeps this program out of the local network.
    public struct Blocked: Error {}

    public static func https() throws -> [String] {
        let hosts = own().flatMap { ip in
            let parts = ip.split(separator: ".")
            return (1...254).map { "\(parts[0]).\(parts[1]).\(parts[2]).\($0)" }.filter { $0 != ip }
        }
        let lock = NSLock()
        nonisolated(unsafe) var open: [String] = [], refused = 0
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 64
        for host in Set(hosts) { queue.addOperation {
            let answer = answers(host)
            lock.withLock {
                if answer == .yes { open.append(host) }
                if answer == .blocked { refused += 1 }
            }
        } }
        queue.waitUntilAllOperationsAreFinished()
        // Missing devices take a moment to fail; a refusal by macOS comes at once and for everybody.
        if open.isEmpty, refused > hosts.count / 2 { throw Blocked() }
        return open.sorted { $0.compare($1, options: .numeric) == .orderedAscending }
    }

    /// Private IPv4 addresses of real networks, no VPN tunnels.
    private static func own() -> [String] {
        var list: UnsafeMutablePointer<ifaddrs>?, found: [String] = []
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var next = list
        while let i = next?.pointee {
            next = i.ifa_next
            guard let a = i.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), i.ifa_flags & UInt32(IFF_UP) != 0,
                  i.ifa_flags & UInt32(IFF_LOOPBACK | IFF_POINTOPOINT) == 0 else { continue }
            let ip = a.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { String(cString: inet_ntoa($0.pointee.sin_addr)) }
            let n = ip.split(separator: ".").compactMap { Int($0) }
            if n.count == 4, n[0] == 10 || (n[0] == 192 && n[1] == 168) || (n[0] == 172 && 16...31 ~= n[1]) { found.append(ip) }
        }
        return Array(Set(found))
    }

    private enum Answer { case yes, no, blocked }

    private static func answers(_ host: String) -> Answer {
        let start = DispatchTime.now().uptimeNanoseconds
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(fd) }
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        var a = sockaddr_in()
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = UInt16(443).bigEndian
        a.sin_addr.s_addr = inet_addr(host)
        let connected = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        let failure = errno
        var p = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0), error: Int32 = 0, size = socklen_t(4)
        if connected == 0 { return .yes }
        if failure == EINPROGRESS {
            guard poll(&p, 1, 700) == 1, getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &size) == 0 else { return .no }
        } else {
            error = failure
        }
        if error == 0 { return .yes }
        return error == EHOSTUNREACH && DispatchTime.now().uptimeNanoseconds - start < 100_000_000 ? .blocked : .no
    }
}
#endif
