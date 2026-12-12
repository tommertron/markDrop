// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "markDrop",
    platforms: [.macOS(.v13)],
    targets: [
        .target(
            name: "MarkDropCore",
            path: "Sources/MarkDropCore"
        ),
        .executableTarget(
            name: "markDrop",
            dependencies: ["MarkDropCore"],
            path: "Sources/markDrop",
            exclude: ["Resources"]
        ),
        .testTarget(
            name: "MarkDropCoreTests",
            dependencies: ["MarkDropCore"],
            path: "Tests/MarkDropCoreTests"
        ),
    ]
)
