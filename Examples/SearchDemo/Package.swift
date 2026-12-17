// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SearchDemo",
    platforms: [.macOS(.v14)],
    dependencies: [.package(name: "Dripper", path: "../..")],
    targets: [
        .executableTarget(name: "SearchDemo", dependencies: ["Dripper"], path: "Sources"),
        .testTarget(name: "SearchDemoTests", dependencies: ["SearchDemo", "Dripper"], path: "Tests"),
    ]
)
