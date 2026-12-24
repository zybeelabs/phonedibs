import Foundation

#if os(macOS)
public func streamSocket(_ family: Int32) -> Int32 { socket(family, SOCK_STREAM, 0) }

private func peerUser(_ fd: Int32) -> uid_t? {
    var uid: uid_t = 0, gid: gid_t = 0
    return getpeereid(fd, &uid, &gid) == 0 ? uid : nil
}

private func peerProcess(_ fd: Int32) -> pid_t? {
    var peer: pid_t = 0, size = socklen_t(MemoryLayout<pid_t>.size)
    return getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &peer, &size) == 0 ? peer : nil
}
#endif

/// Is the other end of this socket a program of the same user?
public func isOwn(_ fd: Int32) -> Bool { peerUser(fd) == getuid() }

/// Clients name their own process; the socket knows who is really there.
public func belongs(_ fd: Int32, to pid: Int32) -> Bool {
    guard var peer = peerProcess(fd) else { return false }
    for _ in 0..<40 {
        if peer == pid { return true }
        guard let p = ProcessInfoLite(peer) else { return false }
        peer = p.parent
    }
    return false
}
