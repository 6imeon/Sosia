// swift-tools-version: 6.2
import PackageDescription

/// Every target: Swift 6 language mode, complete strict concurrency, warnings are errors.
let strict: [SwiftSetting] = [
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
  .enableUpcomingFeature("InferIsolatedConformances"),
  .treatAllWarnings(as: .error),
]
/// UI targets: main actor by default.
let ui = strict + [.defaultIsolation(MainActor.self)]

let package = Package(
  name: "Sosia",
  platforms: [.macOS(.v26)],
  products: [
    .executable(name: "Sosia", targets: ["Sosia"])
  ],
  dependencies: [
    // Phonon text to speech, in process on the Neural Engine (plan 04). v0.8.4, released 2026-12-09. It fetches its
    // compiled core, PhononCore.xcframework, from that release by URL and exact checksum.
    .package(url: "https://github.com/gradium-ai/xn-ptts.git", exact: "0.8.4")
  ],
  targets: [
    // The boxes from SPEC §5, one library each. A folder uses what is below it, never what is above: App, Features,
    // Core, Base (plan 86).
    .target(name: "AudioIO", path: "Sources/Base/AudioIO", swiftSettings: strict),
    .target(
      name: "SpeechModels", dependencies: ["onnxruntime"], path: "Sources/Base/SpeechModels",
      resources: [.copy("Models")], swiftSettings: strict),
    .target(
      name: "Listener", dependencies: ["AudioIO", "SpeechModels"], path: "Sources/Core/Listener", swiftSettings: strict),
    .target(
      name: "Speaker", dependencies: ["AudioIO", .product(name: "ptts", package: "xn-ptts")],
      path: "Sources/Core/Speaker", resources: [.copy("Voices")], swiftSettings: strict),
    // Accessibility plumbing shared by Eyes and Hands (plan 06): the AX actor, attribute reads, geometry.
    .target(name: "AXKit", path: "Sources/Base/AXKit", swiftSettings: strict),
    .target(name: "Safety", path: "Sources/Base/Safety", swiftSettings: strict),
    .target(name: "Eyes", dependencies: ["AXKit"], path: "Sources/Core/Eyes", swiftSettings: strict),
    .target(name: "Hands", dependencies: ["AXKit", "Safety"], path: "Sources/Core/Hands", swiftSettings: strict),
    .target(
      name: "Brain",
      path: "Sources/Core/Brain",
      resources: [
        .copy("Resources/system.md"), .copy("Resources/system-long.md"), .copy("Resources/system-api.md"),
        .copy("Resources/task.md"),
        .copy("Resources/task-api.md"), .copy("Resources/research.md"), .copy("Resources/research-api.md"),
        .copy("Resources/fares.md"), .copy("Resources/watching.md"),
      ],
      swiftSettings: strict),
    // What a widget holds, and where its facts come from (plan 57). It draws nothing.
    .target(name: "WidgetFacts", path: "Sources/Base/WidgetFacts", swiftSettings: strict),
    .target(name: "Overlay", dependencies: ["Safety", "WidgetFacts"], path: "Sources/Core/Overlay", swiftSettings: ui),
    // The app and its features: two folders, one target (plan 86).
    .target(
      name: "SosiaApp",
      dependencies: [
        "AudioIO", "SpeechModels", "Listener", "Speaker", "Brain", "AXKit", "Eyes", "Hands", "Safety", "Overlay",
        "WidgetFacts",
      ],
      path: "Sources", exclude: ["App/Sosia", "Base", "Core", "DevTools"], sources: ["App/SosiaApp", "Features"],
      swiftSettings: ui),
    .executableTarget(name: "Sosia", dependencies: ["SosiaApp"], path: "Sources/App/Sosia", swiftSettings: ui),
    // Development only, never bundled: a typed chat with the brain (plan 02).
    .executableTarget(
      name: "sosia-chat", dependencies: ["Brain"], path: "Sources/DevTools/sosia-chat", swiftSettings: strict),
    // Development only, never bundled: Parakeet against SpeechAnalyzer (plan 03), and scenes of two people through the
    // Listener (plan 83).
    .executableTarget(
      name: "SpeechBench", dependencies: ["Listener", "SpeechModels"], path: "Sources/DevTools/SpeechBench",
      swiftSettings: strict),
    // Development only, never bundled: speaks text through the speaking path and times it (plan 04).
    .executableTarget(
      name: "sosia-say", dependencies: ["AudioIO", "Speaker"], path: "Sources/DevTools/sosia-say", swiftSettings: strict
    ),
    // Development only, never bundled: speechy's scenario suite through the Listener, in virtual time (plan 05).
    .executableTarget(
      name: "sosia-sim", dependencies: ["AudioIO", "Listener", "SpeechModels", "Speaker"],
      path: "Sources/DevTools/sosia-sim", swiftSettings: strict),
    // Development only, never bundled: accessibility coverage per app, counts only (plan 06).
    .executableTarget(
      name: "sosia-axprobe", dependencies: ["AXKit", "Eyes", "Safety"], path: "Sources/DevTools/sosia-axprobe",
      swiftSettings: strict),
    // Test only: an AppKit window with a known accessibility tree (SPEC §12, plan 06).
    .executableTarget(name: "SosiaFixture", path: "Tests/SosiaFixture", swiftSettings: ui),
    // Test only: a chat app whose other side writes, edits and types on cue (plan 80, scripts/chat-demo.sh).
    .executableTarget(name: "ChatDemo", path: "Tests/ChatDemo", swiftSettings: ui),
    // ONNX Runtime 1.32.0, wrapped by scripts/fetch-onnxruntime.sh (plan 03). Not committed.
    .binaryTarget(name: "onnxruntime", path: "Vendor/onnxruntime.xcframework"),
    // Test only: Spark's speech fixtures, from Tests/Fixtures/local/ (scripts/fetch-fixtures.sh).
    .target(
      name: "SpeechTestSupport", dependencies: ["SpeechModels"], path: "Tests/SpeechTestSupport", swiftSettings: strict),

    .testTarget(name: "AudioIOTests", dependencies: ["AudioIO"], swiftSettings: strict),
    .testTarget(
      name: "SpeechModelsTests", dependencies: ["SpeechModels", "SpeechTestSupport"], swiftSettings: strict),
    .testTarget(
      name: "ListenerTests", dependencies: ["Listener", "SpeechModels", "SpeechTestSupport"], swiftSettings: strict),
    .testTarget(name: "SpeakerTests", dependencies: ["AudioIO", "Speaker"], swiftSettings: strict),
    .testTarget(name: "AXKitTests", dependencies: ["AXKit"], swiftSettings: strict),
    .testTarget(name: "SafetyTests", dependencies: ["Safety"], swiftSettings: strict),
    .testTarget(name: "EyesTests", dependencies: ["AXKit", "Eyes"], swiftSettings: strict),
    // Builds the fixture app too, for the integration tests (SOSIA_UI_TESTS=1).
    .testTarget(
      name: "HandsTests", dependencies: ["AXKit", "Eyes", "Hands", "Safety", "SosiaFixture"], swiftSettings: strict),
    .testTarget(name: "BrainTests", dependencies: ["Brain"], swiftSettings: strict),
    .testTarget(name: "WidgetFactsTests", dependencies: ["WidgetFacts"], swiftSettings: strict),
    .testTarget(name: "OverlayTests", dependencies: ["Overlay", "Safety", "WidgetFacts"], swiftSettings: ui),
    .testTarget(
      name: "SosiaAppTests",
      dependencies: [
        "SosiaApp", "AudioIO", "Brain", "Listener", "Overlay", "Speaker", "AXKit", "Eyes", "Hands", "Safety",
        "WidgetFacts", "SpeechModels",
      ],
      swiftSettings: ui),
  ],
  swiftLanguageModes: [.v6]
)
