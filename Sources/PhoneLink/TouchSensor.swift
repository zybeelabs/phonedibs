import Foundation

/// Raw events of the touchscreen. Taps sent by agents are injected above this level, so only real fingers show up here.
public enum TouchSensor {
    public static func open(_ serial: String) throws -> AdbStream {
        guard let device = find(in: try Adb.shell(serial, "getevent -pl")) else { throw PhoneError("no readable touch sensor") }
        return try Adb.open(serial, "shell:getevent -q \(device)")
    }

    /// The touchscreen, not a pen or touchpad: multi-touch and directly on the display.
    static func find(in listing: String) -> String? {
        listing.components(separatedBy: "add device").first {
            $0.contains("ABS_MT_POSITION_X") && $0.contains("INPUT_PROP_DIRECT")
        }?.firstMatch(of: /\/dev\/input\/event\d+/).map { String($0.output) }  // ends up in a shell command
    }
}
