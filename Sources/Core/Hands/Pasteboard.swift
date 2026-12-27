import AppKit
import Synchronization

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
  /// Replaces the contents with plain text only, and calls `whenRead` as the first reader takes it; returns the change
  /// count after.
  func write(text: String, whenRead: @escaping @Sendable () -> Void) async -> Int
  func changeCount() async -> Int
}

/// Text handed over only when an app asks for it, which is how Sosia knows a paste has been read (plan 100). The pasteboard
/// keeps it until something else is put there.
private final class TextOffer: NSObject, NSPasteboardItemDataProvider, Sendable {
  private let text: String
  private let whenRead: @Sendable () -> Void

  init(_ text: String, _ whenRead: @escaping @Sendable () -> Void) {
    self.text = text
    self.whenRead = whenRead
  }

  func pasteboard(_ board: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType)
  {
    item.setString(text, forType: type)
    whenRead()
  }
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

  public func write(text: String, whenRead: @escaping @Sendable () -> Void) async -> Int {
    await MainActor.run { Self.write(text, on: .general, whenRead) }
  }

  @MainActor static func write(_ text: String, on board: NSPasteboard, _ whenRead: @escaping @Sendable () -> Void)
    -> Int
  {
    // This Mac only: what passes through isn't for the user's other devices.
    board.prepareForNewContents(with: .currentHostOnly)
    // Plain text only: a browser hands the page HTML first when there is some (research §2.1).
    let item = NSPasteboardItem()
    item.setDataProvider(TextOffer(text, whenRead), forTypes: [.string])
    item.setData(Data(), forType: transient)
    board.writeObjects([item])
    return board.changeCount
  }

  public func changeCount() async -> Int {
    await MainActor.run { NSPasteboard.general.changeCount }
  }
}

/// Notes when an app reads what Sosia put on the pasteboard, once ⌘V has gone. A clipboard manager may read it before
/// that, which says nothing about the paste.
private final class ReadMark: Sendable {
  private let state = Mutex<(isPressed: Bool, readAt: ContinuousClock.Instant?)>((false, nil))

  func press() { state.withLock { $0.isPressed = true } }
  func read() { state.withLock { if $0.isPressed, $0.readAt == nil { $0.readAt = .now } } }
  var readAt: ContinuousClock.Instant? { state.withLock { $0.readAt } }
}

/// The user's clipboard, borrowed for one paste or a row of them, and given back once at the end (plan 100). Their contents
/// are kept only here, in memory.
public struct BorrowedClipboard {
  /// How long the app has to read the pasteboard after ⌘V when nothing says that it has. A browser reads it while it
  /// handles the key, but the event reaches the page a little later, and a busy page later still.
  public static let readTime: Duration = .milliseconds(500)
  /// How long after an app has read it the next step may go. The page still has to act on what it read, and the reader may
  /// have been a clipboard manager. Excalidraw needed under 80 ms on a computer slowed eight times
  /// (docs/research/lighter-and-quicker.md).
  public static let actTime: Duration = .milliseconds(100)

  /// Sosia never reads or moves a password (SPEC §11), so a paste waits until the user copies something else.
  public static let secret = HandsError.failed(
    "clipboard_secret: the clipboard holds a password from a password manager, so Sosia won't paste over it; ask the user to copy something else first"
  )

  private let board: any Pasteboard
  private let readTime: Duration
  private let actTime: Duration
  private var saved: PasteboardContents?
  /// The change count after Sosia's own last write: another means something else wrote there since.
  private var ours: Int?

  public init(_ board: any Pasteboard, readTime: Duration = readTime, actTime: Duration = actTime) {
    self.board = board
    self.readTime = readTime
    self.actTime = actTime
  }

  /// Puts `text` on the pasteboard, runs `press` (the ⌘V), and returns once the app has had it, or `readTime` has gone
  /// by; says whether it was read. It waits even if `press` threw, as the key may have gone before it did, and Stop doesn't
  /// cut the wait short, so the app never reads the user's own contents instead.
  @discardableResult
  public mutating func paste(_ text: String, press: () async throws -> Void) async throws -> Bool {
    // Theirs, the first time, or when they copied something since the last paste.
    let count = await board.changeCount()
    if saved == nil || ours != count {
      guard !(await board.holdsSecret()) else { throw Self.secret }
      saved = await board.read()
    }
    let mark = ReadMark()
    ours = await board.write(text: text) { mark.read() }
    let pressed: Result<Void, any Error>
    mark.press()
    do {
      try await press()
      pressed = .success(())
    } catch {
      pressed = .failure(error)
    }
    let (end, actTime) = (ContinuousClock.now + readTime, actTime)
    // A task of its own, so cancelling this one doesn't end the wait.
    await Task.detached {
      while mark.readAt == nil, .now < end { try? await Task.sleep(for: .milliseconds(5)) }
      if let readAt = mark.readAt { try? await Task.sleep(until: readAt + actTime) }
    }.value
    try pressed.get()
    return mark.readAt != nil
  }

  /// Puts the user's contents back. If something else wrote to the pasteboard meanwhile, such as the user copying, that
  /// is left alone.
  public mutating func giveBack() async {
    if let saved, let ours, await board.changeCount() == ours { await board.write(saved) }
    (saved, ours) = (nil, nil)
  }
}
