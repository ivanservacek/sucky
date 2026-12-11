// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Core",
    defaultLocalization: "en",
    platforms: [
        .iOS("27.2"),
        .macOS("27.2"),
        .watchOS("27.2"),
    ],
    products: [
        .library(name: "Model", targets: ["Model"]),
        .library(name: "Sequencer", targets: ["Sequencer"]),
        .library(name: "AudioEngine", targets: ["AudioEngine"]),
        .library(name: "Storage", targets: ["Storage"]),
        .library(name: "DesignSystem", targets: ["DesignSystem"]),
        .library(name: "Remote", targets: ["Remote"]),
    ],
    targets: [
        .target(name: "Model"),
        .target(name: "Sequencer", dependencies: ["Model"]),
        .target(
            name: "AudioEngine",
            dependencies: ["Model", "Sequencer"],
            // The render code must keep up with the sound card even in a debug build;
            // unoptimized it runs about fifty times slower and crackles under load.
            swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]
        ),
        .target(name: "Storage", dependencies: ["Model"]),
        .target(name: "DesignSystem"),
        .target(name: "Remote", dependencies: ["Model"]),
        .testTarget(name: "ModelTests", dependencies: ["Model"]),
        .testTarget(name: "SequencerTests", dependencies: ["Sequencer"]),
        .testTarget(name: "AudioEngineTests", dependencies: ["AudioEngine"]),
        .testTarget(name: "StorageTests", dependencies: ["Storage"]),
        .testTarget(name: "DesignSystemTests", dependencies: ["DesignSystem"]),
        .testTarget(name: "RemoteTests", dependencies: ["Remote"]),
    ],
    swiftLanguageModes: [.v6]
)
