// swift-tools-version: 6.2
import PackageDescription
let v5: [SwiftSetting] = [.swiftLanguageMode(.v5)]
let package = Package(
    name: "SayPill", platforms: [.macOS(.v14)],
    // The traits leave out the speaker and prebuilt number-formatting parts.
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8", traits: ["TTS"]),
        .package(url: "https://github.com/sparkle-project/Sparkle.git", exact: "2.11.0"),
    ],
    targets: [
        // Runs the optional translation model. The official build of llama.cpp.
        .binaryTarget(name: "llama", url: "https://github.com/ggml-org/llama.cpp/releases/download/b13721/llama-b13721-xcframework.zip", checksum: "3028175c92adbabddf5838077d7ae15b2b970dbab0a6e6fc2aead3c74c92a4cf"),
        // Runs TinyASR, for languages the big speech models don't know. Made from the code in TinySpeech/, see TinySpeech/build.sh.
        .binaryTarget(name: "TinySpeech", path: "TinySpeech/TinySpeech.xcframework"),
        .target(name: "InputLink", swiftSettings: v5),
        .executableTarget(name: "SayPillInput", dependencies: ["InputLink"], swiftSettings: v5),
        .target(name: "SayPillKit", dependencies: ["InputLink", "llama", "TinySpeech", .product(name: "FluidAudio", package: "FluidAudio"), .product(name: "Sparkle", package: "Sparkle")], swiftSettings: v5),
        .executableTarget(name: "SayPill", dependencies: ["SayPillKit"], swiftSettings: v5),
        .executableTarget(name: "saypill-dev", dependencies: ["SayPillKit"], swiftSettings: v5),
        .testTarget(name: "SayPillKitTests", dependencies: ["SayPillKit", "InputLink"], resources: [.copy("Clips")], swiftSettings: v5),
    ]
)
