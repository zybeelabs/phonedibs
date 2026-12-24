import Foundation

public struct ProcessInfoLite: Sendable {
    public var pid, parent: Int32
    public var start: UInt64
    public var path: String

    #if os(macOS)
    public init?(_ pid: Int32) {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard pid > 1, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        self.pid = pid
        parent = Int32(info.pbi_ppid)
        start = info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec
        var buffer = [UInt8](repeating: 0, count: 4096)
        path = String(decoding: buffer[0..<Int(max(0, proc_pidpath(pid, &buffer, 4096)))], as: UTF8.self)
    }
    #endif
}

public func isAlive(_ c: Client) -> Bool {
    guard c.pid > 0 else { return true }
    #if os(Linux)
    if ProcessInfoLite.hasEnded(c.pid) { return false }
    #endif
    guard let p = ProcessInfoLite(c.pid) else { return kill(c.pid, 0) == 0 || errno == EPERM }
    return c.pidStart == 0 || p.start == c.pidStart
}

#if os(macOS)
/// Stands still while the Mac sleeps, so nobody loses the phone over a closed lid.
public func uptime() -> Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }
#endif

private let agents = ["claude", "codex", "gemini", "opencode", "cursor", "grok", "aider", "goose"]
private let wrappers: Set<String> = ["sh", "bash", "zsh", "dash", "fish", "env", "timeout", "xargs", "make", "phonedibs", "login"]

/// The agent process this call comes from. `--as` tells its subagents apart; nothing is ever guessed or merged.
public func caller(as name: String?, claudePID: Int32?) -> Client {
    var fallback: ProcessInfoLite?
    var found: (String, ProcessInfoLite)?
    var pid = getppid()
    for _ in 0..<32 {
        guard let p = ProcessInfoLite(pid) else { break }
        let parts = p.path.lowercased().split(separator: "/").map(String.init)
        if p.pid == claudePID {
            found = ("claude", p)
        } else if let agent = agents.first(where: { a in parts.contains(a) || parts.last?.hasPrefix(a) == true }) {
            found = (agent, p)
        }
        if found != nil { break }
        if fallback == nil, !wrappers.contains(parts.last ?? "") { fallback = p }
        pid = p.parent
    }
    let process = found?.1 ?? fallback ?? ProcessInfoLite(getppid())
    let kind = found?.0 ?? process?.path.split(separator: "/").last.map(String.init) ?? "shell"
    let id = "\(kind):\(process?.pid ?? 0)" + (name.map { "/\($0)" } ?? "")
    let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).lastPathComponent
    return Client(id: id, label: folder, pid: process?.pid ?? 0, pidStart: process?.start ?? 0)
}
