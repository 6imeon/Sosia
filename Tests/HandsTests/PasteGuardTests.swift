import Foundation
import Synchronization
import Testing

@testable import Hands

/// A pasteboard in memory.
private final class FakePasteboard: Pasteboard {
  private struct State {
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

  func write(text: String) async -> Int {
    await write(PasteboardContents(items: [[.init("public.utf8-plain-text", Data(text.utf8))]]))
  }

  func changeCount() async -> Int { state.withLock { $0.count } }
}

private struct Pressed: Error {}

@Suite struct PasteGuardTests {
  static let mine = PasteboardContents(items: [[.init("public.utf8-plain-text", Data("mine".utf8))]])

  @Test func theTextIsThereForThePasteAndTheUsersContentsComeBack() async throws {
    let board = FakePasteboard()
    let during = Mutex<PasteboardContents?>(nil)
    try await PasteGuard.paste("{\"type\":\"x\"}", on: board, readTime: .zero) {
      let now = await board.read()
      during.withLock { $0 = now }
    }
    #expect(
      during.withLock { $0 }
        == PasteboardContents(items: [[.init("public.utf8-plain-text", Data("{\"type\":\"x\"}".utf8))]]))
    #expect(board.contents == Self.mine)
  }

  @Test func theUsersContentsComeBackWhenThePressFails() async {
    let board = FakePasteboard()
    await #expect(throws: Pressed.self) {
      try await PasteGuard.paste("drawing", on: board, readTime: .zero) { throw Pressed() }
    }
    #expect(board.contents == Self.mine)
  }

  @Test func somethingCopiedMeanwhileIsLeftAlone() async throws {
    let board = FakePasteboard()
    let copied = PasteboardContents(items: [[.init("public.utf8-plain-text", Data("copied".utf8))]])
    try await PasteGuard.paste("drawing", on: board, readTime: .zero) { _ = await board.write(copied) }
    #expect(board.contents == copied)
  }

  @Test func aCopiedPasswordIsNeverReadOrPastedOver() async {
    let board = FakePasteboard(secret: true)
    let pressed = Mutex(false)
    await #expect(throws: HandsError.self) {
      try await PasteGuard.paste("drawing", on: board, readTime: .zero) { pressed.withLock { $0 = true } }
    }
    #expect(!pressed.withLock { $0 })
    #expect(board.contents == Self.mine)
  }

  @Test func theTypesKeepTheirOrder() async throws {
    let board = FakePasteboard()
    let rich = PasteboardContents(items: [
      [.init("public.rtf", Data("r".utf8)), .init("public.utf8-plain-text", Data("p".utf8))]
    ])
    _ = await board.write(rich)
    try await PasteGuard.paste("drawing", on: board, readTime: .zero) {}
    #expect(board.contents.items.first?.map(\.type) == ["public.rtf", "public.utf8-plain-text"])
  }
}
