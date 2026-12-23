import Foundation

/// The input field that has the cursor right now.
public struct Field {
    public enum Kind: Sendable { case password, text, none }

    public let app: String
    public let kind: Kind
    /// Set when the field is in a web page in Chrome.
    public let page: (scheme: String, host: String)?
    private let serial: String
    private let web: (tools: DevTools, context: Int)?

    static let chrome = "com.android.chrome"

    /// Android names the app and the kind of field. For Chrome, the page is asked in a world of its own,
    /// where the page's scripts cannot fake the answer.
    public static func focused(_ serial: String) throws -> Field {
        let (app, kind) = parse(try Adb.shell(serial, "dumpsys input_method"))
        let front = try Adb.shell(serial, "dumpsys window | grep mCurrentFocus")
        guard let app, front.contains(" \(app)/") else { throw PhoneError("no input field has the cursor; tap into it first") }
        guard app == chrome else { return Field(app: app, kind: kind, page: nil, serial: serial, web: nil) }

        let tools = try DevTools.frontPage(serial)
        guard let tree = try tools.call("Page.getFrameTree")["frameTree"] as? [String: Any], let frame = (tree["frame"] as? [String: Any])?["id"] as? String,
              let context = try tools.call("Page.createIsolatedWorld", ["frameId": frame, "worldName": "phonedibs"])["executionContextId"] as? Int
        else { throw PhoneError("the page cannot be checked") }
        let answer = try run(tools, context, "return [location.protocol, location.hostname, document.visibilityState, a ? a.tagName : '', a && a.type || '']", [])
        guard let v = answer as? [String], v.count == 5, v[2] == "visible" else { throw PhoneError("the page is not in front") }
        let kind2: Kind = v[3] != "INPUT" ? .none : v[4] == "password" ? .password : ["text", "email", "tel", ""].contains(v[4]) ? .text : .none
        return Field(app: app, kind: kind2, page: (v[0], v[1]), serial: serial, web: (tools, context))
    }

    /// Text goes over a socket, never into a command line on the Mac or the phone.
    public func fill(_ text: String, enter: Bool, server: Data) throws {
        if let web {
            // The context dies with the page: after a navigation this call fails and nothing is typed.
            let ok = try Self.run(web.tools, web.context, """
                if (!a || a.tagName !== 'INPUT' || a.readOnly || a.disabled) return false;
                a.select();
                if (!document.execCommand('insertText', false, t) || a.value !== t) {
                  Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(a, t);
                  a.dispatchEvent(new Event('input', {bubbles: true})); a.dispatchEvent(new Event('change', {bubbles: true}));
                }
                return a.value === t
                """, [text])
            guard ok as? Bool == true else { throw PhoneError("the field did not accept the text") }
            if enter {
                for type in ["keyDown", "keyUp"] {
                    _ = try web.tools.call("Input.dispatchKeyEvent", ["type": type, "key": "Enter", "code": "Enter", "windowsVirtualKeyCode": 13, "text": type == "keyDown" ? "\r" : ""])
                }
            }
        } else {
            guard text.utf8.allSatisfy({ 0x20...0x7e ~= $0 }) else { throw PhoneError("only letters, digits and signs of an English keyboard can be typed into apps") }
            try Keyboard.type(serial, text, enter: enter, server: server)
        }
    }

    private static func run(_ tools: DevTools, _ context: Int, _ body: String, _ arguments: [String]) throws -> Any? {
        let find = "let a = document.activeElement; while (a && a.shadowRoot && a.shadowRoot.activeElement) a = a.shadowRoot.activeElement;"
        let result = try tools.call("Runtime.callFunctionOn", [
            "functionDeclaration": "function (t) { \(find) \(body) }", "executionContextId": context,
            "arguments": arguments.map { ["value": $0] }, "returnByValue": true,
        ])["result"] as? [String: Any]
        return result?["value"]
    }

    static func parse(_ dump: String) -> (app: String?, kind: Kind) {
        guard dump.contains("mInputStarted=true"),
              let info = dump.range(of: "mInputEditorInfo:", options: .backwards).map({ dump[$0.upperBound...].prefix(1200) }),
              let type = info.firstMatch(of: /inputType=0x([0-9a-f]{1,8})/).flatMap({ UInt32($0.1, radix: 16) }), type != 0,
              let app = info.firstMatch(of: /packageName=([A-Za-z][\w.]*)/).map({ String($0.1) }) else { return (nil, .none) }
        let variation = type & 0xff0
        let secret = (type & 0xf == 1 && [0x80, 0x90, 0xe0].contains(variation)) || (type & 0xf == 2 && variation == 0x10)
        return (app, secret ? .password : .text)
    }
}
