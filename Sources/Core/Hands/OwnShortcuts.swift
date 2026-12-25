import Safety

/// Sosia's own global shortcuts (plan 41). The system hands a shortcut Sosia registered to Sosia, never to the
/// front app, so a key Sosia pressed would fire Sosia's own shortcut: Blender's Ctrl+Space put Sosia to sleep.
/// `setAside` takes the matching shortcut off for one press; `restore` puts it back, once the press has reached
/// the app when `pressed`, at once when nothing was pressed. A key that isn't Sosia's shortcut goes without a wait.
public struct OwnShortcuts: Sendable {
  /// The shortcuts set aside for one press, and the key pressed.
  public struct Token: Sendable, Equatable {
    public let ids: [UInt32]
    public let keyCode: UInt16

    public init(ids: [UInt32], keyCode: UInt16) {
      self.ids = ids
      self.keyCode = keyCode
    }
  }

  public var setAside: @Sendable (KeyChord) async -> Token?
  public var restore: @Sendable (Token, _ pressed: Bool) async -> Void

  public init(
    setAside: @escaping @Sendable (KeyChord) async -> Token?,
    restore: @escaping @Sendable (Token, _ pressed: Bool) async -> Void
  ) {
    self.setAside = setAside
    self.restore = restore
  }

  /// No shortcuts of Sosia's own: tests, and hands made without the app.
  public static let none = OwnShortcuts(setAside: { _ in nil }, restore: { _, _ in })
}
