// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Atoll",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "AtollCore", path: "Modules"),
        .executableTarget(name: "Atoll", dependencies: ["AtollCore"], path: "App"),
        .testTarget(name: "AtollTests", dependencies: ["AtollCore", "Atoll"], path: "Tests")
    ]
)
