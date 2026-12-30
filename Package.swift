// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "BolDaal",
    platforms: [.macOS(.v26)],
    dependencies: [
        // Tells speakers apart; Apple has no API for it. Only that part of the package is built.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8", traits: ["Diarizer"])
    ],
    targets: [
        .executableTarget(name: "BolDaal", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")]),
        .testTarget(name: "BolDaalTests", dependencies: ["BolDaal"]),
    ],
    swiftLanguageModes: [.v5]
)
