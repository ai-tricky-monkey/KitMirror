// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PeaceRelay",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "PeaceRelay"),
        .testTarget(name: "PeaceRelayTests", dependencies: ["PeaceRelay"], path: "SwiftTests")
    ]
)
