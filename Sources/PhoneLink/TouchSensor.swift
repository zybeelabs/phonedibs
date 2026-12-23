import Foundation

/// Raw events of the touchscreen. Taps sent by agents are injected above this level, so only real fingers show up here.
public enum TouchSensor {
    public static func open(_ serial: String) throws -> AdbStream {
        guard let device = find(in: try Adb.shell(serial, "getevent -pl")) else { throw PhoneError("no readable touch sensor") }
        return try Adb.open(serial, "shell:getevent -q \(device)")
    }

    /// Lines look like `0003 0035 000001f4`. Only finger positions and contact count: when the screen wakes up,
    /// the same sensor reports special keys that nobody pressed.
    public static func isTouch(_ line: some StringProtocol) -> Bool {
        let words = line.split(whereSeparator: \.isWhitespace).suffix(3)
        guard words.count == 3, let type = words.first, let code = words.dropFirst().first else { return false }
        return type == "0003" && ["0035", "0036", "0039"].contains(code) || type == "0001" && code == "014a"
    }

    /// The touchscreen, not a pen or touchpad: multi-touch and directly on the display.
    static func find(in listing: String) -> String? {
        listing.components(separatedBy: "add device").first {
            $0.contains("ABS_MT_POSITION_X") && $0.contains("INPUT_PROP_DIRECT")
        }?.firstMatch(of: /\/dev\/input\/event\d+/).map { String($0.output) }  // ends up in a shell command
    }
}
