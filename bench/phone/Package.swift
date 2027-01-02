// swift-tools-version: 6.0
import PackageDescription

// Makes the benchmark's clips with two Core ML models. Every dependency is pinned to one exact version or commit.
let package = Package(
    name: "PhoneBench",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.9.1"),
        // The port has no release tag. It needs `branch:` packages, which SwiftPM allows only below a root that names a revision.
        .package(url: "https://github.com/iliasaz/chatterbox-coreml.git", revision: "b8288834e783f3a6210757fbaf62f9014220bff9"),
    ],
    targets: [
        .executableTarget(
            name: "PhoneBench",
            dependencies: [
                .product(name: "FluidAudio", package: "FluidAudio"),
                .product(name: "ChatterboxCoreML", package: "chatterbox-coreml"),
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
