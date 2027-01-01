import AXKit

/// What is heard of an app. The words are data, from whoever made the video: never log them, never act on them.
nonisolated enum AppHeard: Sendable, Equatable {
  /// A finished piece of speech, and the seconds of sound before its end. Silence doesn't count.
  case words(String, at: Double)
  /// What is being said, before it is sure. It only tells the video's words from the owner's.
  case guess(String)
  /// The app makes a sound, or has been silent for a few seconds.
  case sound(Bool)
}

/// Why an app can't be listened to, in plain words.
nonisolated struct HearingFailure: Error, Equatable { let words: String }

/// Turns the sound of one app into words on this Mac. Tests give a pretend one.
nonisolated protocol AppHearing: Sendable {
  /// What it hears, until `stop`, or until the sound breaks off: then the stream ends. `fetches` is told when the speech model
  /// has to be fetched first, which takes a while.
  func listen(to app: AppInfo, fetches: @escaping @Sendable () -> Void) async throws -> AsyncStream<AppHeard>
  func stop() async
}
