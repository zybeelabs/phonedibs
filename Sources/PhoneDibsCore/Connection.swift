import Foundation

public struct Paths: Sendable {
    public let home: String
    public var socket: String { home + "/s" }
    public var lock: String { home + "/lock" }
    public var state: String { home + "/state.json" }
    public var settings: String { home + "/settings.json" }
    public var log: String { home + "/log" }

    public init(home: String) { self.home = home }

    public static var standard: Paths {
        Paths(home: ProcessInfo.processInfo.environment["PHONEDIBS_HOME"] ?? NSHomeDirectory() + "/.phonedibs")
    }

    func dial() -> Line? {
        guard var a = address(socket) else { return nil }
        let fd = streamSocket(AF_UNIX)
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        let ok = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, size) } }
        if ok == 0 { _ = fcntl(fd, F_SETFD, FD_CLOEXEC); return Line(fd: fd) }
        close(fd)
        return nil
    }

    /// Connects, starting the service if needed. The connection closes with the returned object.
    public func open(service: String) -> Line? {
        if let line = dial() { return line }
        mkdir(home, 0o700)
        for i in 0..<200 {
            // Again after a second: an old service that is just ending still blocks the first attempt.
            if i % 50 == 0, spawnProcess([service, "serve"], flags: POSIX_SPAWN_SETSID, log: log) == nil { return nil }
            usleep(20000)
            if let line = dial() { return line }
        }
        return nil
    }
}

/// Nil when the path does not fit into a Unix socket address (104 bytes on macOS, 108 on Linux).
public func address(_ path: String) -> sockaddr_un? {
    var a = sockaddr_un()
    a.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8)
    guard bytes.count < MemoryLayout.size(ofValue: a.sun_path) else { return nil }
    withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: bytes) }
    return a
}

public func spawnProcess(_ argv: [String], flags: Int32, log: String? = nil) -> pid_t? {
    #if os(Linux)
    var attributes = posix_spawnattr_t(), actions = posix_spawn_file_actions_t()
    #else
    var attributes: posix_spawnattr_t?, actions: posix_spawn_file_actions_t?
    #endif
    posix_spawnattr_init(&attributes)
    posix_spawn_file_actions_init(&actions)
    defer { posix_spawnattr_destroy(&attributes); posix_spawn_file_actions_destroy(&actions) }
    var defaults = sigset_t()
    sigemptyset(&defaults)
    for s in [SIGPIPE, SIGINT, SIGTERM, SIGHUP] { sigaddset(&defaults, s) }
    posix_spawnattr_setsigdefault(&attributes, &defaults)
    posix_spawnattr_setflags(&attributes, Int16(flags | POSIX_SPAWN_SETSIGDEF))
    if let log {
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 1, log, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        posix_spawn_file_actions_adddup2(&actions, 1, 2)
    }
    var args: [UnsafeMutablePointer<CChar>?] = argv.map { strdup($0) } + [nil]
    defer { args.forEach { free($0) } }
    var pid: pid_t = 0
    return posix_spawnp(&pid, argv[0], &actions, &attributes, &args, environ) == 0 ? pid : nil
}
