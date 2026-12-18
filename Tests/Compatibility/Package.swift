// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Compatibility",
    platforms: [.iOS(.v17), .macOS(.v14)],
    dependencies: [.package(name: "Dripper", path: "../..")],
    targets: [
        .target(
            name: "LegacyClient",
            dependencies: ["Dripper"],
            path: "Sources",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "ClientTests",
            dependencies: ["LegacyClient", "Dripper"],
            path: "Tests",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
