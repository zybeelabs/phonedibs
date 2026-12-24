import Foundation
import Testing
@testable import PhoneDibsCore
@testable import PhoneLink

@Test func halfAPictureIsNoPicture() {
    let start = Data([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]), end = Data([0, 0, 0, 0, 0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82])
    #expect(Screencap.isWhole(start + Data(count: 40) + end))
    for bad in [Data(), start, start + end, start + Data(count: 60), Data("error: closed".utf8) + Data(count: 40) + end] { #expect(!Screencap.isWhole(bad)) }
}

#if os(Linux)
@Test func aProcessCannotLieAboutItsParent() {
    let rest = " S 77 1 1 0 -1 0 0 0 0 0 0 0 0 0 20 0 1 0 4242 0 0"
    for name in ["sh", "a) S 1 (b", "x y", ")"] {
        let s = ProcessInfoLite.parse("42 (\(name))" + rest)
        #expect(s?.name == name && s?.parent == 77 && s?.start == 4242 && s?.state == "S", "\(name)")
    }
    for bad in ["", "42", "42 (sh)", "42 (sh) S 77", ") ("] { #expect(ProcessInfoLite.parse(bad) == nil) }
}

@Test func anEndedProcessIsDeadBeforeItsParentNotices() {
    let pid = spawnProcess(["sleep", "30"], flags: 0)!
    let c = Client(id: "a", pid: pid, pidStart: ProcessInfoLite(pid)?.start ?? 0)
    #expect(c.pidStart > 0 && isAlive(c))
    #expect(!isAlive(Client(id: "a", pid: pid, pidStart: c.pidStart + 1)))
    kill(pid, SIGKILL)
    usleep(300_000)
    #expect(kill(pid, 0) == 0)  // still there for signals
    #expect(!isAlive(c))
    waitpid(pid, nil, 0)
    #expect(!isAlive(c))
}

@Test func filesAreOnlyForThisUser() throws {
    let path = NSTemporaryDirectory() + "/phonedibs-\(UUID().uuidString)"
    defer { unlink(path) }
    try Data("x".utf8).writePrivately(to: path)
    var s = stat()
    #expect(lstat(path, &s) == 0 && s.st_mode & 0o777 == 0o600)
}

@Test func theOtherEndIsKnownToTheKernel() {
    var fds: [Int32] = [0, 0]
    #expect(socketpair(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0, &fds) == 0)
    defer { fds.forEach { close($0) } }
    #expect(isOwn(fds[0]) && belongs(fds[0], to: getpid()) && belongs(fds[0], to: getppid()))
    #expect(!belongs(fds[0], to: 999_999_999))
}
#endif
