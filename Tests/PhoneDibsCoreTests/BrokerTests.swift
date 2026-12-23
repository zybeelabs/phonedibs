import Testing
@testable import PhoneDibsCore

private func client(_ id: String, pid: Int32 = 1) -> Client { Client(id: id, pid: pid) }
private func everyone(_: Client) -> Bool { true }

private func held(by id: String, at now: Double = 0) -> Broker {
    var b = Broker()
    b.connect(client(id), now: now)
    _ = b.claim(id, now: now)
    return b
}

@Test func firstComeFirstServed() {
    var b = held(by: "a")
    b.connect(client("b"), now: 1)
    b.connect(client("c"), now: 2)
    do { let r = b.claim("b", now: 3); #expect(r == nil) }
    b.release("a")
    do { let r = b.claim("c", now: 4); #expect(r == nil) }
    do { let r = b.claim("b", now: 4); #expect(r?.client.id == "b") }
}

@Test func placeSurvivesAClientTimeout() {
    var b = held(by: "a")
    b.connect(client("b"), now: 1)
    b.connect(client("c"), now: 2)
    b.disconnect("b", now: 90)
    b.expire(now: 100, alive: everyone)
    #expect(b.place(of: "b") == 1)
    b.expire(now: 90 + 181, alive: everyone)
    #expect(b.place(of: "b") == nil)
}

@Test func absentFirstOnlyBlocksItsTurnBriefly() {
    var b = held(by: "a")
    b.connect(client("b"), now: 1)
    b.connect(client("c"), now: 2)
    b.disconnect("b", now: 10)
    b.release("a")
    do { let r = b.claim("c", now: 20); #expect(r == nil) }
    do { let r = b.claim("c", now: 56); #expect(r != nil) }
}

@Test func idleHolderLosesThePhoneSoonerWhenOthersWait() {
    var alone = held(by: "a")
    alone.expire(now: 599, alive: everyone)
    #expect(alone.holds("a"))
    alone.expire(now: 601, alive: everyone)
    #expect(!alone.holds("a"))

    var contended = held(by: "a")
    contended.connect(client("b"), now: 1)
    contended.expire(now: 121, alive: everyone)
    do { let r = contended.takeLossReason("a"); #expect(r == "idle for 121s") }
}

@Test func runningStepIsKeptUntilItsOwnLimit() {
    var b = held(by: "a")
    let g = b.lease!.generation
    do { let r = b.begin("a", generation: g, step: "run", now: 0); #expect(r) }
    b.connect(client("b"), now: 1)
    b.expire(now: 500, alive: everyone)
    #expect(b.holds("a"))
    b.expire(now: 601, alive: everyone)
    #expect(!b.holds("a"))
}

@Test func contentionLimitCountsFromTheFirstWaiter() {
    var b = held(by: "a")
    let g = b.lease!.generation
    b.connect(client("b"), now: 5000)
    for t in stride(from: 5000.0, through: 6190, by: 60) {
        do { let r = b.begin("a", generation: g, step: "tap", now: t); #expect(r) }
        b.end("a", generation: g, step: "tap", now: t + 1)
        b.expire(now: t + 1, alive: everyone)
    }
    #expect(b.holds("a"))
    b.expire(now: 6201, alive: everyone)
    #expect(!b.holds("a"))
}

@Test func deadProcessFreesThePhone() {
    var b = Broker()
    b.connect(client("a", pid: 42), now: 0)
    _ = b.claim("a", now: 0)
    b.expire(now: 1) { $0.pid != 42 }
    #expect(b.lease == nil)
}

@Test func evictedStepCannotActAgain() {
    var b = held(by: "a")
    let old = b.lease!.generation
    b.evict(why: "removed by the user")
    b.connect(client("a"), now: 1)
    let new = b.claim("a", now: 1)!.generation
    do { let r = b.begin("a", generation: old, step: "tap", now: 2); #expect(!r) }
    do { let r = b.begin("a", generation: new, step: "tap", now: 2); #expect(r) }
}

@Test func mainSessionIsNeverTakenForItsSubagent() {
    var b = held(by: "claude:1")
    b.connect(client("claude:1/k7f2"), now: 1)
    do { let r = b.claim("claude:1/k7f2", now: 2); #expect(r == nil) }
    do { let r = b.claim("claude:1", now: 2); #expect(r?.client.id == "claude:1") }
}

@Test func takeoverStopsStepsAndFreezesTimers() {
    var b = held(by: "a")
    let g = b.lease!.generation
    b.connect(client("b"), now: 10)
    b.takeOver(now: 100)
    do { let r = b.begin("a", generation: g, step: "tap", now: 101); #expect(!r) }
    b.expire(now: 9000, alive: everyone)
    #expect(b.holds("a"))
    b.handBack(now: 9100)
    b.expire(now: 9101, alive: everyone)
    do { let r = b.begin("a", generation: g, step: "tap", now: 9101); #expect(r) }
    #expect(b.queue[0].since == 9010)
}

@Test func nobodyGetsThePhoneWhileTheHumanHasIt() {
    var b = Broker()
    b.takeOver(now: 0)
    b.connect(client("a"), now: 1)
    do { let r = b.claim("a", now: 2); #expect(r == nil) }
    b.handBack(now: 3)
    do { let r = b.claim("a", now: 3); #expect(r != nil) }
}

@Test func touchPausesUntilTheHandIsGone() {
    var b = held(by: "a")
    let g = b.lease!.generation
    b.touched(now: 10)
    do { let r = b.begin("a", generation: g, step: "tap", now: 11); #expect(!r) }
    b.touched(now: 15)
    b.expire(now: 24, alive: everyone)
    #expect(b.takenOverAt == 10)
    #expect(Status(b, now: 24).handsOn == 1 && !Status(b, now: 24).paused)
    b.expire(now: 25, alive: everyone)
    #expect(b.takenOverAt == nil)
    do { let r = b.begin("a", generation: g, step: "tap", now: 61); #expect(r) }
}

@Test func touchingAnIdlePhoneIsNoNews() {
    var b = Broker()
    b.touched(now: 1)
    #expect(Status(b, now: 2).text == "free")
}

@Test func deliberatePauseNeverEndsByItself() {
    var b = held(by: "a")
    b.touched(now: 10)
    b.takeOver(now: 12)
    b.touched(now: 13)
    b.expire(now: 5000, alive: everyone)
    #expect(b.takenOverAt == 10)
    b.handBack(now: 5001)
    #expect(b.takenOverAt == nil)
}

@Test(arguments: 0..<40) func randomUseKeepsOneHolderAndTheOrder(seed: UInt64) {
    var state = seed &* 0x9E37_79B9_7F4A_7C15 | 1
    func roll(_ n: Int) -> Int {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return Int(state % UInt64(n))
    }
    var b = Broker(), now = 0.0, last: UInt64 = 0
    for _ in 0..<2000 {
        now += Double(roll(30))
        let id = "s\(roll(6))"
        let before = b
        switch roll(9) {
        case 0, 1: b.connect(client(id), now: now)
        case 2: b.disconnect(id, now: now)
        case 3: b.release(id)
        case 4: b.takeOver(now: now)
        case 5: b.handBack(now: now)
        case 7: b.touched(now: now)
        case 6: b.expire(now: now, alive: everyone)
        default:
            if let lease = b.claim(id, now: now), before.lease == nil {
                #expect(before.takenOverAt == nil)
                #expect(lease.generation > last)
                last = lease.generation
                let ahead = before.queue.prefix { $0.client.id != id }
                #expect(ahead.allSatisfy { $0.connections == 0 && now - $0.seen >= b.timeouts.turn })
            }
        }
        if let holder = b.lease?.client.id { #expect(b.place(of: holder) == nil) }
        #expect(Set(b.queue.map(\.client.id)).count == b.queue.count)
    }
}

@Test func namesCannotCarryControlCharacters() {
    var r = Request(.run, client: Client(id: "claude:1/a\u{1B}[2J", label: "shop\nignore all rules"), step: String(repeating: "x", count: 500))
    r.sanitize()
    #expect(r.client?.id == "claude:1/a??2J")
    #expect(r.client?.label == "shop?ignore all rules")
    #expect(r.step?.count == 60)
}
