import Foundation

/// The screen as Android itself saves it. Needs no video decoder; coordinates are the ones `input tap` expects.
public enum Screencap {
    public static func png(_ serial: String) throws -> Data {
        guard Adb.isAwake(serial) else { throw PhoneError("the phone's screen is off") }
        let stream = try Adb.open(serial, "exec:screencap -p 2>/dev/null")
        stream.setTimeout(15)
        guard let data = stream.readToEnd(atMost: 64 << 20), isWhole(data) else { throw PhoneError("no picture from the phone") }
        return data
    }

    /// Starts and ends like a PNG: neither an error message nor half a picture.
    static func isWhole(_ data: Data) -> Bool {
        data.count > 45 && data.starts(with: [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
            && data.suffix(12).elementsEqual([0, 0, 0, 0, 0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82])
    }
}
