// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Vocula",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Vocula", path: "Sources", exclude: ["iOS"]),
        .testTarget(name: "VoculaTests", dependencies: ["Vocula"], path: "Tests/VoculaTests"),
    ]
)
