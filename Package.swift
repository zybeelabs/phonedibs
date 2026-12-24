// swift-tools-version: 6.0
import PackageDescription

var targets: [Target] = [
    .target(name: "PhoneDibsCore"),
    .target(name: "PhoneLink", dependencies: ["PhoneDibsCore"]),
    .executableTarget(name: "phonedibs", dependencies: ["PhoneDibsCore", "PhoneLink"]),
    .testTarget(name: "PhoneDibsCoreTests", dependencies: ["PhoneDibsCore", "PhoneLink"]),
]
#if os(macOS)
targets += [
    .executableTarget(name: "PhoneDibsApp", dependencies: ["PhoneDibsCore", "PhoneLink"]),
    .executableTarget(name: "kvmprobe", dependencies: ["PhoneLink"], path: "Tests/kvmprobe"),
]
#endif

let package = Package(
    name: "phonedibs",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "phonedibs", targets: ["phonedibs"])],
    targets: targets
)
