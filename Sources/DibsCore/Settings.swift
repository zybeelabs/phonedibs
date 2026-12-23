import Foundation

public struct Settings: Codable, Sendable {
    /// What the agents' phone is called.
    public var phoneName: String?

    public init(phoneName: String? = nil) { self.phoneName = phoneName }

    public static func load(_ paths: Paths = .standard) -> Settings {
        (try? Data(contentsOf: URL(fileURLWithPath: paths.settings))).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
    }

    public func save(_ paths: Paths = .standard) throws {
        mkdir(paths.home, 0o700)
        try JSONEncoder().encode(self).writePrivately(to: paths.settings)
    }
}
