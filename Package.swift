// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Browline",
    platforms: [.macOS("15.4")],
    targets: [
        .target(name: "NotchCore", swiftSettings: [.enableUpcomingFeature("BareSlashRegexLiterals")]),
        .executableTarget(name: "Browline", dependencies: ["NotchCore"]),
        .testTarget(name: "NotchCoreTests", dependencies: ["NotchCore"]),
    ],
    swiftLanguageModes: [.v5]
)
