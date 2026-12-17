// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ReadingList",
    platforms: [.macOS(.v14), .iOS(.v17)],
    dependencies: [.package(name: "Dripper", path: "../..")],
    targets: [
        .target(name: "ReadingList", dependencies: ["Dripper"], path: "Sources"),
        .testTarget(name: "ReadingListTests", dependencies: ["ReadingList", "Dripper"], path: "Tests"),
    ]
)
