import DibsCore
import Foundation

let usage = """
dibs: one phone, many agents, one queue

  dibs status [--json]          who has the phone, who waits
  dibs exec [--] COMMAND ...    wait for the phone, run COMMAND, keep others out meanwhile
  dibs acquire                  wait for the phone and keep it between commands
  dibs release                  done; the next one may go
  dibs mine / dibs back         you take the phone, agents pause / hand it back
  dibs kick                     take the phone away from the current agent

  --as NAME      tells subagents of one session apart
  --wait SECONDS how long to wait (default 90)

Exit codes: 69 service unreachable, 70 phone lost while running, 75 not run because still waiting
"""

func fail(_ message: String, _ code: Int32) -> Never {
    FileHandle.standardError.write(Data("dibs: \(message)\n".utf8))
    exit(code)
}

let environment = ProcessInfo.processInfo.environment
let paths = Paths(home: environment["DIBS_HOME"] ?? NSHomeDirectory() + "/.phonedibs")
signal(SIGPIPE, SIG_IGN)

func dial() -> Int32? {
    guard var a = address(paths.socket) else { fail("socket path too long: \(paths.socket)", 69) }
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    let size = socklen_t(MemoryLayout<sockaddr_un>.size)
    let ok = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, size) } }
    if ok == 0 { _ = fcntl(fd, F_SETFD, FD_CLOEXEC); return fd }
    close(fd)
    return nil
}

func spawnProcess(_ argv: [String], flags: Int32, log: String? = nil) -> pid_t? {
    var attributes: posix_spawnattr_t?, actions: posix_spawn_file_actions_t?
    posix_spawnattr_init(&attributes); posix_spawn_file_actions_init(&actions)
    defer { posix_spawnattr_destroy(&attributes); posix_spawn_file_actions_destroy(&actions) }
    var defaults = sigset_t()
    sigemptyset(&defaults); sigaddset(&defaults, SIGPIPE); sigaddset(&defaults, SIGINT); sigaddset(&defaults, SIGTERM)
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

/// Connects, starting the service if needed.
func open() -> Line? {
    if let fd = dial() { return Line(fd: fd) }
    mkdir(paths.home, 0o700)
    guard let me = Bundle.main.executablePath, spawnProcess([me, "serve"], flags: POSIX_SPAWN_SETSID, log: paths.log) != nil else { return nil }
    for _ in 0..<150 {
        usleep(20000)
        if let fd = dial() { return Line(fd: fd) }
    }
    return nil
}

func ask(_ request: Request) -> Reply {
    guard let line = open(), line.send(request), let reply = line.receive(Reply.self) else { fail("service unreachable, see \(paths.log)", 69) }
    return reply
}

nonisolated(unsafe) var childGroup: pid_t = 0

func exec(_ command: [String], _ client: Client, wait: Double) -> Never {
    let request = Request(.run, client: client, step: (command[0] as NSString).lastPathComponent, wait: wait)
    guard var line = open(), line.send(request), let first = line.receive(Reply.self) else { fail("service unreachable, see \(paths.log)", 69) }
    guard first.event == .granted else { fail(first.message ?? "not run", 75) }
    if let lost = first.message { FileHandle.standardError.write(Data("dibs: you had lost the phone (\(lost)); the screen may have changed\n".utf8)) }

    let own = isatty(0) == 0  // with a terminal, the child stays in the foreground group
    guard let child = spawnProcess(command, flags: own ? POSIX_SPAWN_SETPGROUP : 0) else { fail("cannot run \(command[0])", 127) }
    childGroup = own ? -child : child
    for s in [SIGINT, SIGTERM, SIGHUP] { signal(s) { kill(childGroup, SIGCONT); kill(childGroup, $0) } }

    let lost = NSLock()
    nonisolated(unsafe) var why: String?
    Thread.detachNewThread {
        while true {
            switch line.receive(Reply.self) {
            case let r? where r.event == .paused: kill(childGroup, SIGSTOP)
            case let r? where r.event == .resumed: kill(childGroup, SIGCONT)
            case let r?:
                lost.withLock { why = r.message ?? "revoked" }
                kill(childGroup, SIGCONT); kill(childGroup, SIGTERM)
                sleep(2)
                kill(childGroup, SIGKILL)
                return
            case nil:  // the service died: it restores our lease when it is back
                guard let again = open(), again.send(request), again.receive(Reply.self)?.event == .granted else {
                    lost.withLock { why = "service gone" }
                    kill(childGroup, SIGKILL)
                    return
                }
                line = again
            }
        }
    }
    var status: Int32 = 0
    while waitpid(child, &status, 0) < 0, errno == EINTR {}
    if let why = lost.withLock({ why }) { fail("stopped, you lost the phone: \(why)", 70) }
    let signalled = status & 0x7f
    exit(signalled == 0 ? (status >> 8) & 0xff : 128 + signalled)
}

var arguments = Array(CommandLine.arguments.dropFirst())
let command = arguments.isEmpty ? "help" : arguments.removeFirst()
var name: String?, wait = 90.0, json = false
parse: while let option = arguments.first {
    switch option {
    case "--as", "--wait":
        guard arguments.count > 1 else { fail("\(option) needs a value", 2) }
        if option == "--as" { name = arguments[1] } else if let s = Double(arguments[1]) { wait = s } else { fail("--wait needs seconds", 2) }
        arguments.removeFirst(2)
    case "--json": json = true; arguments.removeFirst()
    case "--": arguments.removeFirst(); break parse
    default: break parse
    }
}
let me = caller(as: name, claudePID: environment["CLAUDE_PID"].flatMap(Int32.init))

switch command {
case "status":
    let status = ask(Request(.status)).status
    if json, let data = try? JSONEncoder().encode(status) { print(String(decoding: data, as: UTF8.self)) } else { print(status?.text ?? "unknown") }
case "exec":
    guard !arguments.isEmpty else { fail("exec needs a command", 2) }
    exec(arguments, me, wait: wait)
case "acquire":
    let reply = ask(Request(.acquire, client: me, wait: wait))
    guard reply.event == .granted else { fail(reply.message ?? "not granted", 75) }
    print("yours, \(me.id)")
case "release": _ = ask(Request(.release, client: me)); print("released")
case "mine": _ = ask(Request(.takeover)); print("the phone is yours, agents are paused; hand it back with: dibs back")
case "back": _ = ask(Request(.handback)); print("handed back")
case "kick": _ = ask(Request(.evict)); print("done")
case "serve":
    var timeouts = Timeouts()
    if let v = environment["DIBS_IDLE"].flatMap(Double.init) { timeouts.idleContended = v }
    exit(Service(paths, timeouts: timeouts).run(idleExit: environment["DIBS_IDLE_EXIT"].flatMap(Double.init) ?? 600) ? 0 : 1)
case "stop": _ = ask(Request(.stop))
case "help", "-h", "--help": print(usage)
default: fail("unknown command \(command)\n\n\(usage)", 2)
}
