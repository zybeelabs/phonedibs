#if os(Linux)
import Foundation
@preconcurrency import Glibc

/// What macOS offers in other words. The Mac's versions stand next to the code that uses them.
public func streamSocket(_ family: Int32) -> Int32 { socket(family, Int32(SOCK_STREAM.rawValue), 0) }

extension ProcessInfoLite {
    public init?(_ pid: Int32) {
        guard pid > 1, let s = Self.stat(pid) else { return nil }
        self.pid = pid
        parent = s.parent
        start = s.start  // clock ticks since the computer started
        var buffer = [UInt8](repeating: 0, count: 4096)
        let n = readlink("/proc/\(pid)/exe", &buffer, buffer.count)
        // The program of another user cannot be read; its short name will do. After an update the old file is "(deleted)".
        let file = n > 0 ? String(decoding: buffer[0..<n], as: UTF8.self) : s.name
        path = file.hasSuffix(" (deleted)") ? String(file.dropLast(10)) : file
    }

    /// Ended, but its parent has not asked for the result yet. Such a process still answers to signals.
    static func hasEnded(_ pid: Int32) -> Bool { stat(pid).map { "ZX".contains($0.state) } ?? false }

    private static func stat(_ pid: Int32) -> (name: String, state: Character, parent: Int32, start: UInt64)? {
        guard let data = FileManager.default.contents(atPath: "/proc/\(pid)/stat") else { return nil }
        return parse(String(decoding: data, as: UTF8.self))
    }

    /// `42 (name) S 1 ...`. A process chooses its own name, brackets and spaces included: only what follows the last bracket counts.
    static func parse(_ text: String) -> (name: String, state: Character, parent: Int32, start: UInt64)? {
        guard let from = text.firstIndex(of: "("), let to = text.lastIndex(of: ")"), from < to else { return nil }
        let rest = text[text.index(after: to)...].split(whereSeparator: \.isWhitespace)
        guard rest.count > 19, let state = rest[0].first, let parent = Int32(rest[1]), let start = UInt64(rest[19]) else { return nil }
        return (String(text[text.index(after: from)..<to]), state, parent, start)
    }
}

/// Stands still while the computer sleeps, so nobody loses the phone over a closed lid.
public func uptime() -> Double {
    var t = timespec()
    clock_gettime(CLOCK_MONOTONIC, &t)
    return Double(t.tv_sec) + Double(t.tv_nsec) / 1e9
}

/// From spawn.h and sys/socket.h, which show them only to GNU programs.
let POSIX_SPAWN_SETSID: Int32 = 0x80
private struct Credentials { var pid: pid_t = 0, uid: uid_t = .max, gid: gid_t = .max }

/// The kernel's record of who connected.
private func peer(_ fd: Int32) -> Credentials? {
    var who = Credentials(), size = socklen_t(MemoryLayout<Credentials>.size)
    return getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &who, &size) == 0 && size == MemoryLayout<Credentials>.size ? who : nil
}
func peerUser(_ fd: Int32) -> uid_t? { peer(fd)?.uid }
func peerProcess(_ fd: Int32) -> pid_t? { peer(fd)?.pid }

/// Fails if the file is already there, so nobody can put a link in its place.
func createPrivately(_ path: String, _ data: Data) -> Bool {
    let fd = open(path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard fd >= 0 else { return false }
    let written = data.withUnsafeBytes { raw in
        var done = 0
        while done < raw.count {
            let n = write(fd, raw.baseAddress! + done, raw.count - done)
            if n <= 0 { return false }
            done += n
        }
        return true
    }
    return close(fd) == 0 && written
}
#endif
