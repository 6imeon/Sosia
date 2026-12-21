import Synchronization

/// How much of Path B's request a model takes (docs/research/model-list.md §3). Fast mode, `fallbacks`, progress
/// updates and the computer toolset work only on some models, and no list the API offers says which. So the brain
/// sends the full request and, when the API refuses it before the model's first answer, steps down.
public enum RequestFit: Sendable {
  /// Everything: `speed: "fast"` when the owner turned it on, `fallbacks`, progress updates and the computer toolset.
  case full
  /// Without `speed`.
  case normalSpeed
  /// Without `fallbacks` and progress updates, and with Sosia's own screenshot, click, type, key and scroll tools
  /// in place of the computer toolset. Fast mode still goes when it is on.
  case plain
  /// Plain, and without `speed`.
  case plainNormalSpeed

  /// The next step down, or nil from the last. Without fast mode, a step with or without `speed` is the same
  /// request, so only full and plain are tried.
  func next(fast: Bool) -> RequestFit? {
    switch (self, fast) {
    case (.full, true): .normalSpeed
    case (.normalSpeed, true): .plain
    case (.plain, true): .plainNormalSpeed
    case (.full, false), (.normalSpeed, false): .plain
    case (.plain, false), (.plainNormalSpeed, _): nil
    }
  }

  var sendsSpeed: Bool { self == .full || self == .plain }
  var isPlain: Bool { self == .plain || self == .plainNormalSpeed }

  /// The step each model last answered at, while Sosia runs, so a new brain starts there.
  private static let answeredAt = Mutex<[String: RequestFit]>([:])

  /// Where a brain for `model` starts.
  public static func start(for model: String) -> RequestFit { answeredAt.withLock { $0[model] } ?? .full }

  /// Kept only once the model has answered at this step: if even the last step fails, the cause was something else.
  static func record(_ fit: RequestFit, for model: String) { answeredAt.withLock { $0[model] = fit } }

  /// Whether `model` answered only once fast mode was taken out, for the settings window to say. A normal-speed
  /// step is reached only with fast mode on, so it was really tried.
  public static func dropsFast(_ model: String) -> Bool {
    let fit = start(for: model)
    return fit == .normalSpeed || fit == .plainNormalSpeed
  }
}
