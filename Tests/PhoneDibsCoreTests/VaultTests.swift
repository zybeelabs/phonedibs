import Foundation
import Testing
@testable import PhoneDibsCore
@testable import PhoneLink

private func entry(apps: [String] = [], sites: [String] = []) -> Entry {
    Entry(name: "test", user: "someone@example.com", password: "not-a-real-password", apps: apps, sites: sites)
}
private func https(_ host: String) -> Place { .site(scheme: "https:", host: host) }

@Test func siteMustMatchExactly() {
    let e = entry(sites: ["accounts.example.com"])
    #expect(e.problem == nil)
    #expect(e.allows(https("accounts.example.com")))
    for host in ["example.com", "evil-accounts.example.com", "accounts.example.com.evil.net", "accounts.example.co", "xaccounts.example.com", ""] {
        #expect(!e.allows(https(host)), "\(host)")
    }
    #expect(!e.allows(.site(scheme: "http:", host: "accounts.example.com")))
    #expect(!e.allows(.app("accounts.example.com")))
}

@Test func wildcardCoversSubdomainsOnly() {
    let e = entry(sites: ["*.example.com"])
    #expect(e.problem == nil)
    #expect(e.allows(https("a.example.com")) && e.allows(https("a.b.example.com")))
    #expect(!e.allows(https("example.com")) && !e.allows(https("notexample.com")) && !e.allows(https("example.com.evil.net")))
}

@Test(arguments: ["*", "*.com", "*.co.uk", "*.github.io", "*.workers.dev", "com", "https://example.com", "example.com/login", "exa mple.com", "*.*.com", "-a.com", ""])
func tooWideOrBrokenSitesAreRefused(site: String) { #expect(entry(sites: [site]).problem != nil) }

@Test func browsersCannotBeAnAppTarget() {
    #expect(entry(apps: ["com.android.chrome"]).problem != nil)
    #expect(entry(apps: ["com.example.shop"]).problem == nil)
    #expect(entry(apps: ["com.example.shop; reboot"]).problem != nil)
    #expect(entry().problem != nil)
}

@Test func permissionsAreBoundToAgentAndEntry() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var g = Grants()
    let a = Client(id: "a"), site = https("example.com")
    g.ask(a, "shop", site)
    g.ask(a, "shop", site)
    #expect(g.asks.count == 1)
    g.decide(g.asks[0].id, .once, now: now)
    do { let r = [g.use("b", "shop", now: now), g.use("a", "bank", now: now), g.use("a", "shop", now: now), g.use("a", "shop", now: now)]; #expect(r == [false, false, true, false]) }

    g.ask(a, "shop", site)
    g.decide(g.asks[0].id, .today, now: now)
    do { let r = [g.use("a", "shop", now: now), g.use("a", "shop", now: now + 60), g.use("a", "shop", now: now + 86400)]; #expect(r == [true, true, false]) }
    g.forget("shop")
    do { let r = g.use("a", "shop", now: now); #expect(!r) }

    g.ask(a, "shop", site)
    g.decide(g.asks[0].id, .no, now: now)
    #expect(g.isRefused("a", "shop", now: now + 299) && !g.isRefused("a", "shop", now: now + 301))
}

@Test func fieldKindComesFromAndroid() {
    func dump(_ type: String) -> String { "x inputType=0x81 packageName=old.app\n mInputStarted=true\n mInputEditorInfo:\n inputType=0x\(type) imeOptions=0x0\n packageName=com.example.shop autofillId=1" }
    for t in ["81", "91", "e1", "12", "800081"] { #expect(Field.parse(dump(t)) == ("com.example.shop", .password), "\(t)") }
    for t in ["1", "21", "890a1", "2"] { #expect(Field.parse(dump(t)) == ("com.example.shop", .text), "\(t)") }
    #expect(Field.parse(dump("0")).app == nil)
    #expect(Field.parse("mInputEditorInfo: inputType=0x81 packageName=a.b").app == nil)
}

@Test func wakingUpIsNotATouch() {
    for line in ["0001 01c7 00000001", "0000 0000 00000000", "0001 01c7 00000000\r", "", "0003"] { #expect(!TouchSensor.isTouch(line), "\(line)") }
    for line in ["0003 0035 000001f4", "0003 0039 00000012\r", "0001 014a 00000001", "/dev/input/event6: 0003 0036 00000100"] { #expect(TouchSensor.isTouch(line), "\(line)") }
}

@Test func aPhoneOfTheirOwn() {
    let today = Date(timeIntervalSince1970: 1_800_000_000)  // January 2027
    let own = HomeCheck.judge("version=16\npatch=2026-11-01\nsim=ABSENT\naccounts=1\ncontacts=0\n", today: today)
    #expect(own.count == 5 && own.allSatisfy(\.good))
    let private_ = HomeCheck.judge("version=9\r\npatch=2020-03-05\r\nsim=LOADED,ABSENT\r\naccounts=4\r\ncontacts=212\r\n", today: today)
    #expect(private_.count == 5 && !private_.contains(where: \.good))
    #expect(HomeCheck.judge("sim=\naccounts=", today: today).isEmpty)
}
