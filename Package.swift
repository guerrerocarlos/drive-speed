// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DriveSpeed",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "DriveSpeed", targets: ["DriveSpeed"])],
    targets: [
        .target(name: "DriveSpeedCore"),
        .executableTarget(name: "DriveSpeed", dependencies: ["DriveSpeedCore"]),
        .testTarget(name: "DriveSpeedCoreTests", dependencies: ["DriveSpeedCore"])
    ]
)
