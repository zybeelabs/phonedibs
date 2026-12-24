#if os(macOS)
import CoreMedia
import CryptoKit
import Foundation

/// A KVM that sees the phone's HDMI picture and acts as its USB keyboard: PiKVM, and GL.iNet Comet, whose software is
/// a relative of it. Written against the HTTP and WebSocket interface; no code from kvmd.
public final class KVM: NSObject, @unchecked Sendable {
    public let host: String
    private let fingerprint: String?
    private var seen: String?
    private var token = ""
    private var stopped = false
    private let lock = NSLock()
    private var session: URLSession!

    /// Accepts any certificate, but then never has anything to give away: only used to ask whether this is a KVM at all.
    private let anonymous: Bool

    /// Without a fingerprint nothing is ever sent, see `look`.
    public init(host: String, fingerprint: String?, anonymous: Bool = false) throws {
        guard host.wholeMatch(of: /[A-Za-z0-9]([A-Za-z0-9.\-]{0,251}[A-Za-z0-9])?(:\d{1,5})?/) != nil else { throw PhoneError("this is not an address: \(host.prefix(60))") }
        self.host = host
        self.fingerprint = fingerprint
        self.anonymous = anonymous
        super.init()
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = anonymous || fingerprint == nil ? 4 : 10
        c.httpCookieAcceptPolicy = .never
        c.httpShouldSetCookies = false
        c.urlCache = nil
        c.connectionProxyDictionary = [:]  // straight to the device, never through a proxy
        session = URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }

    public func close() {
        lock.withLock { stopped = true }
        session.invalidateAndCancel()
    }

    /// The SHA-256 of the certificate a host presents. The connection ends before a single byte is sent.
    public static func look(_ host: String) throws -> String {
        let kvm = try KVM(host: host, fingerprint: nil)
        defer { kvm.close() }
        _ = try? kvm.request("GET", "/")
        guard let seen = kvm.lock.withLock({ kvm.seen }) else { throw PhoneError("nothing answers at \(host)") }
        return seen
    }

    /// Whether a host talks like a PiKVM or a Comet. Sends no login.
    public static func isKVM(_ host: String) -> Bool {
        guard let kvm = try? KVM(host: host, fingerprint: nil, anonymous: true) else { return false }
        defer { kvm.close() }
        do { _ = try kvm.request("GET", "/api/auth/check"); return false } catch { return error.localizedDescription.contains("accept the login") }
    }

    public func login(user: String, password: String) throws {
        guard fingerprint != nil, !anonymous else { throw PhoneError("the certificate has not been confirmed") }
        var form = URLComponents()
        form.queryItems = [URLQueryItem(name: "user", value: user), URLQueryItem(name: "passwd", value: password)]
        // URLComponents leaves + alone, but a form reads it as a space.
        let body = Data((form.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
        let (answer, response) = try request("POST", "/api/auth/login", body: body, type: "application/x-www-form-urlencoded")
        let cookie = response.value(forHTTPHeaderField: "Set-Cookie")?.firstMatch(of: /auth_token=([A-Za-z0-9._\-]+)/).map { String($0.1) }
        try use(token: cookie ?? (answer["token"] as? String) ?? "")
    }

    public func use(token: String) throws {
        guard token.wholeMatch(of: /[A-Za-z0-9._\-]{8,512}/) != nil else { throw PhoneError("the KVM did not accept the login") }
        self.token = token
    }

    // MARK: state

    public struct State: Sendable {
        public var keyboard: Bool
        public var picture: Bool
    }

    public func state() throws -> State {
        let hid = try request("GET", "/api/hid").0, streamer = try request("GET", "/api/streamer").0
        let source = (streamer["streamer"] as? [String: Any])?["source"] as? [String: Any]
        return State(keyboard: (hid["keyboard"] as? [String: Any])?["online"] as? Bool ?? false, picture: source?["online"] as? Bool ?? false)
    }

    // MARK: keyboard

    /// Names as in web pages: `KeyA`, `Enter`, `ShiftLeft`. A chord is pressed together: `MetaLeft+KeyI`.
    public func press(_ chord: String) throws {
        let keys = chord.split(separator: "+").map(String.init)
        guard (1...4).contains(keys.count), keys.allSatisfy({ $0.wholeMatch(of: /[A-Z][A-Za-z0-9]{1,20}/) != nil }) else { throw PhoneError("unknown key \(chord.prefix(40))") }
        _ = try request("POST", "/api/hid/events/send_shortcut?keys=\(keys.joined(separator: ","))")
    }

    public func type(_ text: String) throws {
        guard text.utf8.count <= 500, text.utf8.allSatisfy({ 0x20...0x7e ~= $0 }) else { throw PhoneError("the KVM keyboard types English letters, digits and signs, at most 500") }
        _ = try request("POST", "/api/hid/print?limit=0&keymap=en-us", body: Data(text.utf8), type: "text/plain")
    }

    // MARK: picture

    /// H.264 as it comes from the KVM. Blocks until `close`, an error, or `handle` returns false.
    /// Several callers may watch at the same time.
    public func video(patience: Double = 8, _ handle: (_ units: Data, _ key: Bool) -> Bool) throws {
        let control = socket("/api/ws?stream=1"), media = socket("/api/media/ws")
        defer {
            control.cancel(with: .goingAway, reason: nil)
            media.cancel(with: .goingAway, reason: nil)
        }
        @Sendable func drain() { control.receive { if case .success = $0 { drain() } } }
        drain()
        var started = false, pinged = Date.distantPast, last = Date(), pending: Box?
        while !lock.withLock({ stopped }) {
            if Date().timeIntervalSince(pinged) > 1 {
                pinged = Date()
                control.send(.string(#"{"event_type":"ping","event":{}}"#)) { _ in }
                media.send(.data(Data([0]))) { _ in }
            }
            guard let message = try receive(media, min(1, patience), &pending) else {
                if Date().timeIntervalSince(last) > patience { throw PhoneError("no picture from the KVM; is the phone's screen off?") }
                continue
            }
            switch message {
            case let .string(text) where !started && text.contains("h264"):
                started = true
                media.send(.string(#"{"event_type":"start","event":{"type":"video","format":"h264"}}"#)) { _ in }
            case let .data(d) where d.count > 6 && d.count < 8 << 20 && d[d.startIndex] == 1:
                last = Date()
                if !handle(Data(d.dropFirst(2)), d[d.startIndex + 1] == 1) { return }
            default: break
            }
        }
    }

    private func receive(_ socket: URLSessionWebSocketTask, _ seconds: Double, _ pending: inout Box?) throws -> URLSessionWebSocketTask.Message? {
        // One receive stays pending over several calls, otherwise messages would get lost.
        if pending == nil {
            let box = Box()
            pending = box
            socket.receive { result in
                box.result = result
                box.done.signal()
            }
        }
        guard let box = pending, box.done.wait(timeout: .now() + seconds) == .success else { return nil }
        pending = nil
        return try box.result?.get()
    }

    private final class Box: @unchecked Sendable {
        let done = DispatchSemaphore(value: 0)
        var result: Result<URLSessionWebSocketTask.Message, Error>?
    }

    // MARK: transport

    private func prepare(_ path: String, scheme: String) -> URLRequest {
        var r = URLRequest(url: URL(string: "\(scheme)://\(host)\(path)")!)
        if !token.isEmpty {
            r.setValue("auth_token=\(token)", forHTTPHeaderField: "Cookie")  // PiKVM
            r.setValue(token, forHTTPHeaderField: "token")  // Comet
        }
        return r
    }

    private func socket(_ path: String) -> URLSessionWebSocketTask {
        let task = session.webSocketTask(with: prepare(path, scheme: "wss"))
        task.maximumMessageSize = 8 << 20
        task.resume()
        return task
    }

    @discardableResult
    private func request(_ method: String, _ path: String, body: Data? = nil, type: String = "") throws -> ([String: Any], HTTPURLResponse) {
        var r = prepare(path, scheme: "https")
        r.httpMethod = method
        r.httpBody = body
        if body != nil { r.setValue(type, forHTTPHeaderField: "Content-Type") }
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var outcome: (Data?, URLResponse?, Error?)  // written before the signal, read after it
        session.dataTask(with: r) { outcome = ($0, $1, $2); done.signal() }.resume()
        done.wait()
        guard let response = outcome.1 as? HTTPURLResponse else {
            if let fingerprint, let now = lock.withLock({ seen }), now != fingerprint {
                throw PhoneError("the KVM at \(host) shows another certificate than the one you confirmed. Nothing was sent. If you reset the KVM, remove it and add it again")
            }
            throw PhoneError("the KVM at \(host) does not answer")
        }
        // Errors carry the status only: an answer could repeat what was sent.
        if [401, 403].contains(response.statusCode) { throw PhoneError("the KVM did not accept the login") }
        guard response.statusCode == 200 else { throw PhoneError("the KVM answered with error \(response.statusCode)") }
        let json = outcome.0.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        return (json?["result"] as? [String: Any] ?? [:], response)
    }
}

extension KVM: URLSessionDelegate, URLSessionTaskDelegate {
    public func urlSession(_: URLSession, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust, let trust = challenge.protectionSpace.serverTrust,
              let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else { return completionHandler(.cancelAuthenticationChallenge, nil) }
        let shown = SHA256.hash(data: SecCertificateCopyData(leaf) as Data).map { String(format: "%02x", $0) }.joined()
        lock.withLock { seen = shown }
        if shown == fingerprint || (anonymous && token.isEmpty) { completionHandler(.useCredential, URLCredential(trust: trust)) } else { completionHandler(.cancelAuthenticationChallenge, nil) }
    }

    /// A redirect could carry the login to another host.
    public func urlSession(_: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse, newRequest _: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
#endif
