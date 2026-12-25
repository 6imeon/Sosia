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
    // The boxes from SPEC §5, one library each.
    .target(name: "AudioIO", swiftSettings: strict),
    .target(
      name: "SpeechModels", dependencies: ["onnxruntime"], resources: [.copy("Models")], swiftSettings: strict),
    .target(name: "Listener", dependencies: ["AudioIO", "SpeechModels"], swiftSettings: strict),
    .target(
      name: "Speaker", dependencies: ["AudioIO", .product(name: "ptts", package: "xn-ptts")],
      resources: [.copy("Voices")], swiftSettings: strict),
    // Accessibility plumbing shared by Eyes and Hands (plan 06): the AX actor, attribute reads, geometry.
    .target(name: "AXKit", swiftSettings: strict),
    .target(name: "Safety", swiftSettings: strict),
    .target(name: "Eyes", dependencies: ["AXKit"], swiftSettings: strict),
    .target(name: "Hands", dependencies: ["AXKit", "Safety"], swiftSettings: strict),
    .target(
      name: "Brain",
      resources: [
        .copy("Resources/system.md"), .copy("Resources/system-api.md"), .copy("Resources/task.md"),
        .copy("Resources/task-api.md"), .copy("Resources/research.md"), .copy("Resources/research-api.md"),
        .copy("Resources/fares.md"),
      ],
      swiftSettings: strict),
    // What a widget holds, and where its facts come from (plan 57). It draws nothing.
    .target(name: "Widgets", swiftSettings: strict),
    .target(name: "Overlay", dependencies: ["Safety", "Widgets"], swiftSettings: ui),
    .target(
      name: "SosiaApp",
      dependencies: [
        "AudioIO", "SpeechModels", "Listener", "Speaker", "Brain", "AXKit", "Eyes", "Hands", "Safety", "Overlay",
        "Widgets",
      ],
      swiftSettings: ui),
    .executableTarget(name: "Sosia", dependencies: ["SosiaApp"], swiftSettings: ui),
    // Development only, never bundled: a typed chat with the brain (plan 02).
    .executableTarget(name: "sosia-chat", dependencies: ["Brain"], swiftSettings: strict),
    // Development only, never bundled: Parakeet against SpeechAnalyzer (plan 03), and scenes of two people through the
    // Listener (plan 83).
    .executableTarget(name: "SpeechBench", dependencies: ["Listener", "SpeechModels"], swiftSettings: strict),
    // Development only, never bundled: speaks text through the speaking path and times it (plan 04).
    .executableTarget(name: "sosia-say", dependencies: ["AudioIO", "Speaker"], swiftSettings: strict),
    // Development only, never bundled: speechy's scenario suite through the Listener, in virtual time (plan 05).
    .executableTarget(
      name: "sosia-sim", dependencies: ["AudioIO", "Listener", "SpeechModels", "Speaker"], swiftSettings: strict),
    // Development only, never bundled: accessibility coverage per app, counts only (plan 06).
    .executableTarget(name: "sosia-axprobe", dependencies: ["AXKit", "Eyes", "Safety"], swiftSettings: strict),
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
    .testTarget(name: "WidgetsTests", dependencies: ["Widgets"], swiftSettings: strict),
    .testTarget(name: "OverlayTests", dependencies: ["Overlay", "Safety", "Widgets"], swiftSettings: ui),
    .testTarget(
      name: "SosiaAppTests",
      dependencies: [
        "SosiaApp", "AudioIO", "Brain", "Listener", "Overlay", "Speaker", "AXKit", "Eyes", "Hands", "Safety",
        "Widgets", "SpeechModels",
      ],
      swiftSettings: ui),
  ],
  swiftLanguageModes: [.v6]
)
