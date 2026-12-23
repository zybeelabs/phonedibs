// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "phonedibs",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "dibs", targets: ["dibs"])],
    targets: [
        .target(name: "DibsCore"),
        .target(name: "PhoneLink"),
        .executableTarget(name: "dibs", dependencies: ["DibsCore", "PhoneLink"]),
        .executableTarget(name: "PhoneDibsApp", dependencies: ["DibsCore", "PhoneLink"]),
        .executableTarget(name: "kvmprobe", dependencies: ["PhoneLink"], path: "Tests/kvmprobe"),
        .testTarget(name: "DibsCoreTests", dependencies: ["DibsCore", "PhoneLink"]),
    ]
)
