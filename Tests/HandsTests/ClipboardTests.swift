import Foundation
import Safety
import Synchronization
import Testing

import class AppKit.NSPasteboard

@testable import Hands

/// A pasteboard in memory.
private final class FakePasteboard: Pasteboard {
  private struct State {
    var whenRead: (@Sendable () -> Void)?
    var contents = PasteboardContents(items: [[.init("public.utf8-plain-text", Data("mine".utf8))]])
    var count = 1
    var secret = false
  }
  private let state = Mutex(State())

  init(secret: Bool = false) { state.withLock { $0.secret = secret } }

  func holdsSecret() async -> Bool { state.withLock { $0.secret } }

  var contents: PasteboardContents { state.withLock { $0.contents } }

  func read() async -> PasteboardContents { contents }

  func write(_ contents: PasteboardContents) async -> Int {
    state.withLock {
      $0.contents = contents
      $0.count += 1
      return $0.count
    }
  }

  func write(text: String, whenRead: @escaping @Sendable () -> Void) async -> Int {
    state.withLock { $0.whenRead = whenRead }
    return await write(PasteboardContents(items: [[.init("public.utf8-plain-text", Data(text.utf8))]]))
  }

  /// An app, or a clipboard manager, takes what is there.
  func take() -> String {
    let (whenRead, contents) = state.withLock { ($0.whenRead, $0.contents) }
    whenRead?()
    return contents.items.first?.first.map { String(decoding: $0.data, as: UTF8.self) } ?? ""
  }

  func copyPassword() async {
    _ = await write(PasteboardContents(items: [[.init("public.utf8-plain-text", Data("hunter2".utf8))]]))
    state.withLock { $0.secret = true }
  }

  func changeCount() async -> Int { state.withLock { $0.count } }
}

private struct Pressed: Error {}

@Suite struct BorrowedClipboardTests {
  static let mine = PasteboardContents(items: [[.init("public.utf8-plain-text", Data("mine".utf8))]])

  private func borrow(_ board: FakePasteboard) -> BorrowedClipboard {
    BorrowedClipboard(board, readTime: .milliseconds(30), actTime: .milliseconds(5))
  }

  @Test func aRowOfPastesBorrowsTheClipboardOnce() async throws {
    let board = FakePasteboard()
    var clipboard = borrow(board)
    let taken = Mutex<[String]>([])
    for text in ["one", "two", "three"] {
      #expect(try await clipboard.paste(text) { taken.withLock { $0.append(board.take()) } })
    }
    #expect(taken.withLock { $0 } == ["one", "two", "three"])
    await clipboard.giveBack()
    #expect(board.contents == Self.mine)
  }

  @Test func itGoesOnSoonAfterTheAppHasReadIt() async throws {
    let board = FakePasteboard()
    var clipboard = BorrowedClipboard(board, readTime: .seconds(20), actTime: .milliseconds(20))
    let start = ContinuousClock.now
    #expect(try await clipboard.paste("drawing") { _ = board.take() })
    #expect((.milliseconds(20) ... .seconds(10)).contains(.now - start))
  }

  @Test func aReadBeforeTheKeyIsNotTheApps() async throws {
    let board = FakePasteboard()
    var clipboard = borrow(board)
    let start = ContinuousClock.now
    let wasRead = try await clipboard.paste("drawing") {}
    #expect(!wasRead)
    // Nobody read it, so the whole time was given.
    #expect(.now - start >= .milliseconds(30))
  }

  @Test func theUsersContentsComeBackWhenThePressFails() async {
    let board = FakePasteboard()
    var clipboard = borrow(board)
    await #expect(throws: Pressed.self) { try await clipboard.paste("drawing") { throw Pressed() } }
    await clipboard.giveBack()
    #expect(board.contents == Self.mine)
  }

  @Test func somethingCopiedMeanwhileIsLeftAlone() async throws {
    let board = FakePasteboard()
    var clipboard = borrow(board)
    let copied = PasteboardContents(items: [[.init("public.utf8-plain-text", Data("copied".utf8))]])
    try await clipboard.paste("one") { _ = await board.write(copied) }
    // It is theirs now, and comes back after the next paste too.
    try await clipboard.paste("two") {}
    await clipboard.giveBack()
    #expect(board.contents == copied)
  }

  @Test func aCopiedPasswordIsNeverReadOrPastedOver() async throws {
    let board = FakePasteboard(secret: true)
    let pressed = Mutex(false)
    var clipboard = borrow(board)
    await #expect(throws: HandsError.self) { try await clipboard.paste("drawing") { pressed.withLock { $0 = true } } }
    #expect(!pressed.withLock { $0 })
    #expect(board.contents == Self.mine)

    // Nor one copied between two pastes.
    let other = FakePasteboard()
    var row = borrow(other)
    try await row.paste("one") {}
    await other.copyPassword()
    await #expect(throws: HandsError.self) { try await row.paste("two") {} }
    await row.giveBack()
    #expect(other.take() == "hunter2")
  }

  @Test func theTypesKeepTheirOrder() async throws {
    let board = FakePasteboard()
    let rich = PasteboardContents(items: [
      [.init("public.rtf", Data("r".utf8)), .init("public.utf8-plain-text", Data("p".utf8))]
    ])
    _ = await board.write(rich)
    var clipboard = borrow(board)
    try await clipboard.paste("drawing") {}
    await clipboard.giveBack()
    #expect(board.contents.items.first?.map(\.type) == ["public.rtf", "public.utf8-plain-text"])
  }

  /// macOS's own pasteboard, one of this test's own: the text is asked for only when it is read, and only once.
  @Test @MainActor func theRealPasteboardSaysWhenItIsRead() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let reads = Mutex(0)
    let count = SystemPasteboard.write("héllo\nthere", on: board) { reads.withLock { $0 += 1 } }
    #expect(board.changeCount == count && reads.withLock { $0 } == 0)
    // Looking at the types, as a clipboard manager should, isn't reading.
    #expect(board.types?.contains(SystemPasteboard.transient) == true && reads.withLock { $0 } == 0)
    #expect(board.string(forType: .string) == "héllo\nthere")
    #expect(board.string(forType: .string) == "héllo\nthere" && reads.withLock { $0 } == 1)
  }
}

@Suite struct LongTextTests {
  static let long = String(repeating: "A line of an email.\n", count: 20)

  private func field(_ role: String?, bundle: String = "com.apple.mail", label: String? = nil, secure: Bool = false)
    -> TargetFacts
  {
    TargetFacts(bundleID: bundle, role: role, label: label, isSecure: secure)
  }

  @Test func onlyLongTextInATextFieldIsPasted() {
    #expect(LongText.isPasted(Self.long, into: field("AXTextArea")))
    #expect(LongText.isPasted(Self.long, into: field("AXTextField", label: "Subject")))
    #expect(!LongText.isPasted("See you at six", into: field("AXTextArea")))
    #expect(!LongText.isPasted(Self.long, into: field(nil)))
    #expect(!LongText.isPasted(Self.long, into: field("AXWebArea")))
    #expect(!LongText.isPasted(Self.long, into: field("AXTextField", secure: true)))
  }

  /// A new line at the end presses Return, as when it is typed: pasted, a message would be left unsent.
  @Test func newLinesAtTheEndArePressed() {
    #expect(LongText.parts("Dear Sam,\nHello\n\n") == ("Dear Sam,\nHello", 2))
    #expect(LongText.parts("Hello") == ("Hello", 0))
    #expect(LongText.parts("\n") == ("", 1))
  }

  @Test func aTerminalIsTypedInto() {
    for bundle in RiskTables.terminals {
      #expect(!LongText.isPasted(Self.long, into: field("AXTextArea", bundle: bundle)))
    }
    let inEditor = field("AXTextArea", bundle: "com.microsoft.VSCode", label: "Terminal 1, zsh")
    #expect(!LongText.isPasted(Self.long, into: inEditor))
  }

  @Test func theFieldIsReadBack() {
    func outcome(_ before: String?, _ after: String?, wasRead: Bool = true) -> LongText.Outcome {
      LongText.outcome(of: Self.long, before: before, after: after, wasRead: wasRead)
    }
    let shown = "Hello " + Self.long.replacingOccurrences(of: "\n", with: "\r\n\r\n")
    #expect(outcome("Hello ", shown) == .whole)
    #expect(outcome("", "A line of an em") == .unsure)
    #expect(outcome(nil, nil) == .unsure)
    // The same text was there before, so seeing it proves nothing.
    #expect(outcome(Self.long, Self.long) == .unsure)
    #expect(outcome(Self.long, Self.long + Self.long) == .whole)
    // Typed instead only when nothing took it and nothing changed, so it never goes in twice.
    #expect(outcome("Hi", "Hi", wasRead: false) == .refused)
    #expect(outcome("Hi", "Hi", wasRead: true) == .unsure)
    #expect(outcome("Hi", "Hi!", wasRead: false) == .unsure)
  }
}
