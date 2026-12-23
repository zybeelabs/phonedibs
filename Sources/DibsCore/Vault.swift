import Foundation

/// A login that agents may use but never see. It leaves the Keychain only on its way into the phone.
public struct Entry: Codable, Sendable {
    public var name, user, password: String
    public var apps, sites: [String]

    public init(name: String, user: String, password: String, apps: [String], sites: [String]) {
        self.name = name
        self.user = user
        self.password = password
        self.apps = apps
        self.sites = sites.map { $0.lowercased() }
    }

    static let browsers = ["com.android.chrome", "com.sec.android.app.sbrowser", "org.mozilla.firefox", "com.brave.browser",
                           "com.microsoft.emmx", "com.opera.browser", "com.duckduckgo.mobile.android"]

    /// Why this entry must not be saved.
    public var problem: String? {
        if !isName(name) { return "a name has 1 to 40 of a-z, 0-9, dot, dash and underscore" }
        if password.isEmpty || password.utf8.count > 300 || user.utf8.count > 300 { return "the password or user name is empty or too long" }
        if apps.isEmpty && sites.isEmpty { return "name at least one app or site where it may be used" }
        if let bad = apps.first(where: { $0.wholeMatch(of: /[A-Za-z]\w*(\.\w+)+/) == nil }) { return "\(plain(bad)) is not an app id" }
        if let bad = apps.first(where: Self.browsers.contains) { return "\(bad) is a browser and would allow every site; name the site instead" }
        if let bad = sites.first(where: { !isSite($0) }) { return "\(plain(bad)) is not a site; use accounts.example.com or *.example.com" }
        return nil
    }

    public func allows(_ place: Place) -> Bool {
        switch place {
        case let .app(id): apps.contains(id) && !Self.browsers.contains(id)
        case let .site(scheme, host):
            (scheme == "https:" || (scheme == "http:" && host == "localhost")) && sites.contains {
                $0 == host || ($0.hasPrefix("*.") && host.hasSuffix($0.dropFirst()))
            }
        }
    }
}

public func isName(_ s: String) -> Bool { s.wholeMatch(of: /[a-z0-9][a-z0-9._\-]{0,39}/) != nil }

private func isSite(_ s: String) -> Bool {
    if s == "localhost" { return true }
    let host = s.hasPrefix("*.") ? String(s.dropFirst(2)) : s
    // A wildcard needs two labels below the top level that people cannot register under, so *.com and *.co.uk are refused.
    let labels = host.split(separator: ".", omittingEmptySubsequences: false)
    let shared = ["co", "com", "net", "org", "gov", "ac", "edu", "github", "gitlab", "vercel", "netlify", "pages", "workers", "web", "herokuapp", "appspot"]
    guard labels.count >= 2, labels.allSatisfy({ $0.wholeMatch(of: /[a-z0-9]([a-z0-9\-]{0,61}[a-z0-9])?/) != nil }) else { return false }
    return !s.hasPrefix("*.") || labels.count > 2 || !shared.contains(String(labels[0]))
}

/// Where the cursor is, as reported by the phone itself.
public enum Place: Sendable, Equatable, CustomStringConvertible {
    case app(String)
    case site(scheme: String, host: String)

    public var description: String {
        switch self {
        case let .app(id): plain(id)
        case let .site(_, host): plain(host)
        }
    }
}

public struct Ask: Codable, Sendable, Equatable {
    public var id: Int
    public var client, label, entry, place: String

    public init(id: Int, client: String, label: String, entry: String, place: String) {
        self.id = id
        self.client = client
        self.label = label
        self.entry = entry
        self.place = place
    }
}

public enum Decision: String, Codable, Sendable { case once, today, no }

/// Which agent may use which entry. Lives only in memory: after a restart everything is asked again.
public struct Grants: Sendable {
    public private(set) var asks: [Ask] = []
    private var allowed: [String: (until: Date, once: Bool)] = [:]
    private var refused: [String: Date] = [:]
    private var counter = 0

    public init() {}

    private func key(_ client: String, _ entry: String) -> String { client + "\n" + entry }

    /// True if allowed; a single permission is used up by this call.
    public mutating func use(_ client: String, _ entry: String, now: Date) -> Bool {
        let k = key(client, entry)
        guard let grant = allowed[k], grant.until > now else { return false }
        if grant.once { allowed[k] = nil }
        return true
    }

    public func isRefused(_ client: String, _ entry: String, now: Date) -> Bool { refused[key(client, entry)].map { $0 > now } ?? false }

    /// One open question per agent and entry, however often it asks.
    public mutating func ask(_ client: Client, _ entry: String, _ place: Place) {
        guard !asks.contains(where: { $0.client == client.id && $0.entry == entry }) else { return }
        counter += 1
        asks.append(Ask(id: counter, client: client.id, label: client.label, entry: entry, place: place.description))
    }

    public mutating func withdraw(_ client: String, _ entry: String) { asks.removeAll { $0.client == client && $0.entry == entry } }

    public mutating func decide(_ id: Int, _ decision: Decision, now: Date) {
        guard let ask = asks.first(where: { $0.id == id }) else { return }
        asks.removeAll { $0.id == id }
        let k = key(ask.client, ask.entry)
        switch decision {
        case .no: refused[k] = now + 300
        case .once: allowed[k] = (now + 120, true)
        case .today: allowed[k] = (Calendar.current.startOfDay(for: now) + 86400, false)
        }
    }

    /// The entry was changed or removed: nobody keeps an old permission.
    public mutating func forget(_ entry: String) {
        allowed = allowed.filter { !$0.key.hasSuffix("\n" + entry) }
        asks.removeAll { $0.entry == entry }
    }
}
