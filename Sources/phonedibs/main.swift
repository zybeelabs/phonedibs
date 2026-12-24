import PhoneDibsCore
import Foundation
import PhoneLink

#if os(macOS)
let usage = """
phonedibs: a phone for your agents

  phonedibs status [--json]          who has the phone, who waits
  phonedibs setup [kvm]              open the setup window
  phonedibs exec [--] COMMAND ...    wait for the phone, run COMMAND, keep others out meanwhile
  phonedibs acquire                  wait for the phone and keep it between commands
  phonedibs release                  done; the next one may go
  phonedibs shot FILE.png [--sharp]  picture of the screen; needs no turn. --sharp: from the phone itself
  phonedibs fill NAME [--enter]      type a stored password into the field with the cursor
  phonedibs fill NAME --user         type its user name
  phonedibs vault list               names of the stored logins
  phonedibs vault add NAME --user USER [--site HOST] [--app ID]
  phonedibs vault remove NAME        both only for a person, with Touch ID
  phonedibs vault allow|today|deny ID  answer an agent that wants to sign in
  phonedibs pause / phonedibs resume      agents stop where they are / go on
  phonedibs kick                     take the phone away from the current agent
  phonedibs skill                    instructions for an agent
  phonedibs check                    is it really a phone of their own?
  phonedibs read                     text on the screen with coordinates
  phonedibs kvm                      Comet or PiKVM: see `phonedibs kvm help`

  --as NAME      tells subagents of one session apart
  --wait SECONDS how long to wait, 90 by default

Exit codes: 69 service unreachable, 70 phone lost while running, 75 not run because still waiting
"""
#else
let usage = """
phonedibs: a phone for your agents

  phonedibs status [--json]          who has the phone, who waits
  phonedibs exec [--] COMMAND ...    wait for the phone, run COMMAND, keep others out meanwhile
  phonedibs acquire                  wait for the phone and keep it between commands
  phonedibs release                  done; the next one may go
  phonedibs shot FILE.png            picture of the screen; needs no turn
  phonedibs pause / phonedibs resume      agents stop where they are / go on
  phonedibs kick                     take the phone away from the current agent
  phonedibs skill                    instructions for an agent
  phonedibs check                    is it really a phone of their own?

  --as NAME      tells subagents of one session apart
  --wait SECONDS how long to wait, 90 by default

Not on Linux yet: setup, read, vault, fill, kvm

Exit codes: 69 service unreachable, 70 phone lost while running, 75 not run because still waiting
"""
#endif

func fail(_ message: String, _ code: Int32) -> Never {
    FileHandle.standardError.write(Data("phonedibs: \(message)\n".utf8))
    exit(code)
}

let environment = ProcessInfo.processInfo.environment
let paths = Paths.standard
let service = Bundle.main.executablePath ?? CommandLine.arguments[0]
signal(SIGPIPE, SIG_IGN)

func ask(_ request: Request) -> Reply {
    guard let line = paths.open(service: service), line.send(request), let reply = line.receive(Reply.self) else { fail("service unreachable, see \(paths.log)", 69) }
    return reply
}

nonisolated(unsafe) var childGroup: pid_t = 0

func exec(_ command: [String], _ client: Client, wait: Double) -> Never {
    let request = Request(.run, client: client, step: (command[0] as NSString).lastPathComponent, wait: wait)
    guard let opened = paths.open(service: service), opened.send(request), let first = opened.receive(Reply.self) else { fail("service unreachable, see \(paths.log)", 69) }
    nonisolated(unsafe) var line = opened  // used by the reader thread only
    guard first.event == .granted else { fail(first.message ?? "not run", 75) }
    if let lost = first.message { FileHandle.standardError.write(Data("phonedibs: you had lost the phone (\(lost)); the screen may have changed\n".utf8)) }

    // adb lists a phone once per cable and network; without a choice every adb command would fail.
    if environment["ANDROID_SERIAL"] == nil, let phone = try? Adb.phones().first { setenv("ANDROID_SERIAL", phone.serial, 1) }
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
                guard let again = paths.open(service: service), again.send(request), again.receive(Reply.self)?.event == .granted else {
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

/// From the app's resources, or from the source tree during development.
func resource(_ name: String, source: String) throws -> Data {
    let here = URL(fileURLWithPath: Bundle.main.executablePath ?? "").resolvingSymlinksInPath().deletingLastPathComponent()
    var places = [here.appending(path: "../Resources/\(name)")]
    var folder = here
    for _ in 0..<5 { folder.deleteLastPathComponent(); places.append(folder.appending(path: source)) }
    guard let data = places.lazy.compactMap({ try? Data(contentsOf: $0) }).first else { throw PhoneError("\(name) is missing; please install PhoneDibs again") }
    return data
}

#if os(macOS)
func videoServer() throws -> Data { try resource("scrcpy-server", source: "vendor/scrcpy-server") }
#endif

func answer(_ reply: Reply) {
    guard reply.event == .ok else { fail(reply.message ?? "failed", reply.event == .busy ? 75 : reply.event == .revoked ? 70 : 1) }
    if let text = reply.message, !text.isEmpty { print(text) }
}

#if os(macOS)
func vault(_ words: [String]) {
    var words = words[...]
    let verb = words.popFirst() ?? "list", what = words.popFirst() ?? ""
    switch verb {
    case "list": answer(ask(Request(.vaultList)))
    case "remove": var r = Request(.vaultRemove); r.name = what; answer(ask(r))
    case "allow", "today", "deny":
        var r = Request(.decide)
        r.ask = Int(what)
        r.decision = verb == "allow" ? .once : verb == "today" ? .today : .no
        answer(ask(r))
    case "add":
        var entry = Entry(name: what, user: "", password: "-", apps: [], sites: [])
        while let option = words.popFirst() {
            guard let value = words.popFirst() else { fail("\(option) needs a value", 2) }
            switch option {
            case "--user": entry.user = value
            case "--site": entry.sites.append(value.lowercased())
            case "--app": entry.apps.append(value)
            default: fail("unknown option. A password is never an argument; phonedibs asks for it", 2)
            }
        }
        if let problem = entry.problem { fail(problem, 2) }
        entry.password = hiddenLine("Password for \(what): ")
        var r = Request(.vaultAdd)
        r.entry = entry
        answer(ask(r))
    default: fail("vault knows list, add, remove, allow, today and deny", 2)
    }
}

/// Only from a real terminal: a password in a pipe or an argument has already been seen by somebody.
func hiddenLine(_ prompt: String) -> String {
    #if PHONEDIBS_TEST
    return readLine() ?? ""
    #else
    var buffer = [CChar](repeating: 0, count: 1024)
    guard readpassphrase(prompt, &buffer, buffer.count, RPP_REQUIRE_TTY) != nil else { fail("a person has to do this in a terminal", 2) }
    defer { buffer.withUnsafeMutableBytes { _ = memset_s($0.baseAddress, $0.count, 0, $0.count) } }
    return String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    #endif
}
#endif

var arguments = Array(CommandLine.arguments.dropFirst())
let command = arguments.isEmpty ? "help" : arguments.removeFirst()
var name: String?, wait = 90.0, json = false
// Options may stand anywhere, except after the command that `exec` runs.
var rest: [String] = []
while let word = arguments.first {
    switch word {
    case "--as", "--wait":
        guard arguments.count > 1 else { fail("\(word) needs a value", 2) }
        if word == "--as" { name = arguments[1] } else if let s = Double(arguments[1]), s >= 0 { wait = s } else { fail("--wait needs seconds", 2) }
        arguments.removeFirst(2)
        continue
    case "--json": json = true
    default:
        if command == "exec" {
            if word == "--" { arguments.removeFirst() }
            rest = arguments
            arguments = []
            continue
        }
        rest.append(word)
    }
    arguments.removeFirst()
}
arguments = rest
#if os(macOS)
// Through the link in the terminal, macOS would take us for another program and prepare text recognition anew (30 s).
if command == "read" || command == "warmup" || (command == "kvm" && ["read", "heal"].contains(arguments.first)) {
    let real = URL(fileURLWithPath: service).resolvingSymlinksInPath().path
    if real != service {
        var all: [UnsafeMutablePointer<CChar>?] = ([real] + CommandLine.arguments.dropFirst()).map { strdup($0) } + [nil]
        execv(real, &all)
    }
}
#endif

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
#if os(macOS)
case "fill":
    guard let entry = arguments.first, !entry.hasPrefix("-") else { fail("fill needs the name of an entry", 2) }
    var r = Request(.fill, client: me, wait: wait)
    r.name = entry
    for flag in arguments.dropFirst() {
        switch flag {
        case "--user": r.user = true
        case "--enter": r.enter = true
        default: fail("unknown option", 2)
        }
    }
    answer(ask(r))
case "vault": vault(arguments)
case "read":
    do {
        let image = try screen()
        for l in try Reader.lines(image) { print("\"\(l.text)\" @\(Int(l.x * Double(image.width))),\(Int(l.y * Double(image.height)))") }
    } catch { fail(error.localizedDescription, 1) }
case "setup":
    let app = URL(fileURLWithPath: service).resolvingSymlinksInPath().deletingLastPathComponent().appending(path: "../..").standardizedFileURL.path
    guard app.hasSuffix(".app") else { fail("the app is not installed", 1) }
    _ = spawnProcess(["/usr/bin/open", "-n", app, "--args", arguments.first == "kvm" ? "--setup-kvm" : "--setup"], flags: 0)
case "warmup": Reader.warmUp()
case "kvm": kvmCommand(arguments, wait: wait)
#else
case "vault", "fill", "read", "kvm", "setup": fail("\(command) is not available on Linux: \(missing[command] ?? "")", 1)
#endif
case "check":
    do {
        guard let phone = try Adb.phones().first else { fail("no phone connected", 69) }
        for f in try HomeCheck.run(phone.serial) { print("\(f.good ? "ok  " : "look")  \(f.text)") }
    } catch { fail(error.localizedDescription, 1) }
case "skill":
    do {
        let text = String(decoding: try resource("SKILL.md", source: "plugin/skills/phonedibs/SKILL.md"), as: UTF8.self)
        print(text.replacing(/\A---\n(.|\n)*?\n---\n+/, with: "", maxReplacements: 1))
    } catch { fail(error.localizedDescription, 1) }
case "shot":
    guard let file = arguments.first else { fail("shot needs a file", 2) }
    do {
        #if os(macOS)
        try Snapshot.png(try screen(sharp: arguments.contains("--sharp"))).writePrivately(to: file)
        #else
        guard let phone = try Adb.phones().first else { fail("no phone connected", 69) }
        try Screencap.png(phone.serial).writePrivately(to: file)
        #endif
        print(file)
    } catch { fail(error.localizedDescription, 1) }
case "release": _ = ask(Request(.release, client: me)); print("released")
case "pause": _ = ask(Request(.takeover)); print("agents are paused; go on with: phonedibs resume")
case "resume": _ = ask(Request(.handback)); print("agents go on")
case "kick": _ = ask(Request(.evict)); print("done")
case "serve":
    var timeouts = Timeouts()
    if let v = environment["PHONEDIBS_IDLE"].flatMap(Double.init) { timeouts.idleContended = v }
    exit(Service(paths, timeouts: timeouts).run(idleExit: environment["PHONEDIBS_IDLE_EXIT"].flatMap(Double.init) ?? 600, watchTouches: environment["PHONEDIBS_TOUCH"] != "0") ? 0 : 1)
case "stop": _ = ask(Request(.stop))
case "help", "-h", "--help": print(usage)
default: fail("unknown command \(command)\n\n\(usage)", 2)
}
