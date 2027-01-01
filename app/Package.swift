// swift-tools-version: 5.9
import PackageDescription

// The Mac app links the Blood core, which ../core/build.sh puts here. Run that first.
let core = Context.packageDirectory + "/../core/build"

let package = Package(
    name: "Vocula",
    platforms: [.macOS("14.4")],  // The oldest macOS the Blood compiler builds for.
    targets: [
        .systemLibrary(name: "CVoculaCore", path: "CVoculaCore"),
        .executableTarget(
            name: "Vocula", dependencies: ["CVoculaCore"], path: "Sources", exclude: ["iOS"],
            linkerSettings: [.unsafeFlags(["\(core)/libvocula_core.a"])]),
    ]
)
