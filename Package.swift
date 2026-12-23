// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "phonedibs",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "phonedibs", targets: ["phonedibs"])],
    targets: [
        .target(name: "PhoneDibsCore"),
        .target(name: "PhoneLink"),
        .executableTarget(name: "phonedibs", dependencies: ["PhoneDibsCore", "PhoneLink"]),
        .executableTarget(name: "PhoneDibsApp", dependencies: ["PhoneDibsCore", "PhoneLink"]),
        .executableTarget(name: "kvmprobe", dependencies: ["PhoneLink"], path: "Tests/kvmprobe"),
        .testTarget(name: "PhoneDibsCoreTests", dependencies: ["PhoneDibsCore", "PhoneLink"]),
    ]
)
