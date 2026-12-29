// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Notchly",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "MixIO"),
        .executableTarget(name: "Notchly", dependencies: ["MixIO"], path: "Sources/Notchly"),
    ]
)
