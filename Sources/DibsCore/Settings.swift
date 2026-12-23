import Foundation

public struct Settings: Codable, Sendable {
    /// What the agents' phone is called.
    public var phoneName: String?
    /// Pixels of the upright phone, to cut it out of a KVM's picture and to tap at the right place.
    public var phoneWidth, phoneHeight: Int?
    public var phoneAspect: Double { Double(phoneWidth ?? 1080) / Double(max(phoneHeight ?? 2340, 1)) }
    public var setupDone: Bool?
    /// Where the KVM was seen last. Only a hint: its certificate decides.
    public var kvmHost: String?

    public init() {}

    public static func change(_ edit: (inout Settings) -> Void) {
        var s = load()
        edit(&s)
        try? s.save()
    }

    public static func load(_ paths: Paths = .standard) -> Settings {
        (try? Data(contentsOf: URL(fileURLWithPath: paths.settings))).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
    }

    public func save(_ paths: Paths = .standard) throws {
        mkdir(paths.home, 0o700)
        try JSONEncoder().encode(self).writePrivately(to: paths.settings)
    }
}
