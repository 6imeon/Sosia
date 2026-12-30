import AXKit
import Brain
import Foundation
import Overlay
import Testing

@testable import SosiaApp

/// Sosia puts the finished list right itself (plan 110).
@MainActor
struct ReviewAsideTests {
  private let window = FakeWindow()
  private let talk: ReviewTalk
  private let rig: HostRig

  init() async throws {
    talk = ReviewTalk(desk: ReviewDesk(home: window.home), sight: window.sight)
    rig = HostRig(answer: .confirmed, latestWords: "Not yet", review: talk, frontWindow: { FakeWindow.app })
    try talk.desk.start("Slides", app: FakeWindow.app, window: 3)
    for (id, said) in ["Too dark", "Too light", "Too long"].enumerated() {
      #expect(await talk.keep(said) == .kept)
      try talk.desk.edit(id + 1) { $0.title = said }
    }
    talk.desk.finish()
  }

  private var now: ReviewDesk.Running? { talk.desk.current }
  private var isListShown: Bool { now.flatMap { ReviewSign.sheet($0) } != nil }

  private func review(_ arguments: JSONValue) async -> String {
    await rig.call("review", arguments).firstText ?? ""
  }

  @Test func aStepOrAMarkPutsTheListAside() async throws {
    defer { window.clean() }
    #expect(isListShown)
    // Looking, answering and music leave it.
    for (name, arguments) in [
      ("ui_snapshot", [:]), ("pace", ["pace": "quick"]), ("clear_marks", [:]), ("history", [:]),
    ] as [(String, JSONValue)] {
      _ = await rig.call(name, arguments)
      #expect(isListShown, "\(name)")
    }
    for (name, arguments) in [
      ("click", ["x": 300, "y": 300, "because": "user"]), ("type", ["text": "Hello", "because": "user"]),
      ("highlight", ["rect": [1, 1, 9, 9]]),
    ] as [(String, JSONValue)] {
      _ = await rig.call(name, arguments)
      #expect(!isListShown && now?.isAside == true, "\(name)")
      #expect(await review(["action": "show"]).hasPrefix("ok"))
      #expect(isListShown && now?.isAside == false)
    }
  }

  /// A task may type behind the owner's window: only a step in front takes the list away, at the gate.
  @Test func aTasksTypingLeavesTheList() async {
    defer { window.clean() }
    let task = HostRig(answer: .confirmed, role: TaskHostTests.role(), review: talk, frontWindow: { FakeWindow.app })
    _ = await task.call("type", ["text": "Hello", "because": "user"])
    #expect(isListShown)
  }

  @Test func afterStopTheListStays() async {
    defer { window.clean() }
    rig.stop.stop()
    _ = await rig.call("click", ["x": 300, "y": 300, "because": "user"])
    #expect(isListShown)
  }

  /// All of them, then the looks; one that isn't right keeps what was tried.
  @Test func whatItChangedIsLookedAt() async throws {
    defer { window.clean() }
    #expect(talk.desk.stepAside() && !talk.desk.stepAside())
    #expect(talk.line?.contains("Still to change: 1 Too dark (at ") == true)
    #expect(now.flatMap(ReviewSign.asideLine) == "Your list · 3 to go")
    #expect(await review(["action": "fixed", "id": 9, "did": "x"]).contains("no item 9"))
    #expect(await review(["action": "fixed", "id": 1, "did": "Lighter text"]).contains("Left to change: 2, 3"))
    #expect(await review(["action": "fixed", "id": 3, "did": "Cut in half"]).contains("Left to change: 2."))
    #expect(talk.line?.contains("Changed by you, not looked at yet: 1, 3") == true)
    // "Send the rest": without those, until they turn out wrong.
    #expect(try rig.host.reviewToSend(ToolArgs(["review": []], known: ["review"])).review?.items.map(\.id) == [2])

    let list = await review(["action": "check"])
    #expect(list.contains("2 to look at") && list.contains("you: changed: Lighter text") && !list.contains("Too light"))
    window.set { $0.grey = 0.3 }
    #expect(await review(["action": "look", "id": 1]).contains("side by side"))
    #expect(isListShown)
    // Another step takes before and after away too, and the round goes on.
    _ = await rig.call("click", ["x": 300, "y": 300, "because": "user"])
    #expect(!isListShown && now?.isChecking == true && now?.isAside == false)
    #expect(await review(["action": "settle", "id": 1, "good": true]).contains("Not looked at yet: 3"))
    let end = await review(["action": "settle", "id": 3, "good": false])
    #expect(end.contains("Not right yet: 3") && end.contains("another way") && end.contains("Nothing done about: 2"))
    #expect(now == nil)
    let kept = try #require(talk.desk.latest?.review)
    #expect(kept[3]?.tried == ["changed: Cut in half"] && kept[3]?.said == ["Too long", "Not yet"])
    #expect(kept.undone.map(\.id) == [2, 3])
    #expect(kept.markdown.contains("Sosia says: changed: Lighter text"))
  }

  /// The review with something changed by Sosia comes before a newer one with nothing done, also after its list was closed.
  @Test func closedItIsStillKnown() async throws {
    defer { window.clean() }
    talk.desk.close()
    #expect(await review(["action": "fixed", "id": 2, "did": "Darker"]).hasPrefix("ok"))
    try talk.desk.start("Site", app: FakeWindow.app, window: 3, at: .now + 60)
    #expect(await talk.keep("Too wide") == .kept)
    talk.desk.finish()
    talk.desk.stepAside()
    #expect(await review(["action": "check"]).contains("Too light"))
    #expect(now?.review.subject == "Slides")
  }

  /// A new one can begin while a list is aside, and "finish" lets go of it.
  @Test func anotherCanBegin() async throws {
    defer { window.clean() }
    talk.desk.stepAside()
    #expect(await review(["action": "start"]).hasPrefix("ok"))
    #expect(talk.desk.isOn && talk.desk.all.count == 2)
    #expect(talk.desk.finish() == nil)
    #expect(await review(["action": "show"]).hasPrefix("ok"))
    talk.desk.stepAside()
    #expect(await review(["action": "finish"]).hasPrefix("ok") && now == nil && talk.desk.last != nil)
  }
}
