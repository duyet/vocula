// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Timbre",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "Timbre", path: "Sources", exclude: ["iOS"])]
)
