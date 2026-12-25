import AppKit

// The pasteboard, for pasting a drawing into a whiteboard and putting the user's own clipboard back after it
// (docs/plan/20-live-diagrams.md; research live-diagrams.md §2.1, §3.1).

/// Everything on the pasteboard: each item's data by type, in the item's own order, which says which type an app
/// prefers. Kept in memory only for the moment of a paste, and never logged.
public struct PasteboardContents: Sendable, Equatable {
  public struct Flavor: Sendable, Equatable {
    public var type: String
    public var data: Data

    public init(_ type: String, _ data: Data) {
      self.type = type
      self.data = data
    }
  }

  public var items: [[Flavor]]

  public init(items: [[Flavor]]) {
    self.items = items
  }
}

/// The system pasteboard, or a fake one in tests.
public protocol Pasteboard: Sendable {
  /// Whether a password manager marked what is there as secret (nspasteboard.org), found from the types alone.
  func holdsSecret() async -> Bool
  func read() async -> PasteboardContents
  /// Replaces the contents; returns the change count after.
  @discardableResult func write(_ contents: PasteboardContents) async -> Int
  /// Replaces the contents with plain text only; returns the change count after.
  func write(text: String) async -> Int
  func changeCount() async -> Int
}

/// `NSPasteboard.general`, used on the main actor.
public struct SystemPasteboard: Pasteboard {
  /// Marks Sosia's own text as passing through, so clipboard managers don't keep it (nspasteboard.org).
  static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
  /// How password managers mark a copied password (nspasteboard.org).
  static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

  public init() {}

  public func holdsSecret() async -> Bool {
    await MainActor.run { NSPasteboard.general.types?.contains(Self.concealed) ?? false }
  }

  public func read() async -> PasteboardContents {
    await MainActor.run {
      let items = NSPasteboard.general.pasteboardItems ?? []
      return PasteboardContents(
        items: items.map { item in
          item.types.compactMap { type in item.data(forType: type).map { .init(type.rawValue, $0) } }
        })
    }
  }

  public func write(_ contents: PasteboardContents) async -> Int {
    await MainActor.run {
      let board = NSPasteboard.general
      board.clearContents()
      let items = contents.items.map { flavors in
        let item = NSPasteboardItem()
        for flavor in flavors { item.setData(flavor.data, forType: NSPasteboard.PasteboardType(flavor.type)) }
        return item
      }
      if !items.isEmpty { board.writeObjects(items) }
      return board.changeCount
    }
  }

  public func write(text: String) async -> Int {
    await MainActor.run {
      let board = NSPasteboard.general
      board.clearContents()
      // Plain text only: a browser hands the page HTML first when there is some (research §2.1).
      board.setString(text, forType: .string)
      board.setData(Data(), forType: Self.transient)
      return board.changeCount
    }
  }

  public func changeCount() async -> Int {
    await MainActor.run { NSPasteboard.general.changeCount }
  }
}

public enum PasteGuard {
  /// How long the app has to read the pasteboard after ⌘V before the user's contents go back. A browser reads it
  /// while it handles the key, but the event reaches the page a little later, and a busy page later still.
  public static let readTime: Duration = .milliseconds(500)

  /// Sosia never reads or moves a password (SPEC §11), so a paste waits until the user copies something else.
  public static let secret = HandsError.failed(
    "clipboard_secret: the clipboard holds a password from a password manager, so Sosia won't paste over it; ask the user to copy something else first"
  )

  /// Puts `text` on the pasteboard, runs `press` (the ⌘V), waits `readTime`, then puts the user's contents back,
  /// whether or not `press` threw: the key may have gone before it did. The wait isn't cut short by Stop, so the app
  /// never reads the user's own contents instead. If something else wrote to the pasteboard meanwhile, such as the
  /// user copying, that is left alone.
  public static func paste(
    _ text: String, on board: some Pasteboard, readTime: Duration = readTime, press: () async throws -> Void
  ) async throws {
    guard !(await board.holdsSecret()) else { throw secret }
    let saved = await board.read()
    let ours = await board.write(text: text)
    let pressed: Result<Void, any Error>
    do {
      try await press()
      pressed = .success(())
    } catch {
      pressed = .failure(error)
    }
    // A task of its own, so cancelling this one doesn't end the wait.
    try? await Task.detached { try await Task.sleep(for: readTime) }.value
    await putBack(saved, on: board, ifStill: ours)
    try pressed.get()
  }

  private static func putBack(_ saved: PasteboardContents, on board: some Pasteboard, ifStill ours: Int) async {
    guard await board.changeCount() == ours else { return }
    await board.write(saved)
  }
}
