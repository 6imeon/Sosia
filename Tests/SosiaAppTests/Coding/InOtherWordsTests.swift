import Brain
import Foundation
import Safety
import Testing

@testable import SosiaApp

/// "The foot slides" goes to the agent with what that is called, after one press (plan 105).
struct InOtherWordsTests {
  typealias Lab = HandoverTests.Lab

  @MainActor private func rig(_ lab: Lab, _ answer: ConfirmAnswer = .confirmed, _ turns: String...) -> HostRig {
    let runner = JobRunner(handovers: lab.handovers) { _, _ in throw BrainFailure("none") }
    return HostRig(
      answer: answer, jobs: lab.desk, runner: runner, latestWords: turns.last ?? "", turns: turns,
      projects: ProjectHome(lab.home.path))
  }

  private static let sliding: JSONValue = [
    "called": "Foot sliding", "could_be": "Speed that doesn't match the stride",
    "where": "The deer, on the forest track",
  ]

  private static func tell(_ more: [String: JSONValue] = [:]) -> JSONValue {
    let basic: [String: JSONValue] = ["action": "tell", "id": "t1", "terms": [sliding]]
    return .object(basic.merging(more) { $1 })
  }

  @MainActor @Test func theirWordsTheTermAndTheGuessAreShownAndSent() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    let rig = rig(lab, .confirmed, "The foot shouldn't slide")
    #expect(await rig.call("task", Self.tell()).firstText == "ok: t1 has it")
    let asked = try #require(rig.asked.list.withLock { $0.first })
    #expect(asked.summary == "Send this to Claude Code for “Tide”?")
    #expect(
      asked.facts == [
        AskedFact("You said", "The foot shouldn't slide", look: .quote),
        AskedFact("It’s called", "Foot sliding", look: .term),
        AskedFact("It could be", "Speed that doesn't match the stride", look: .guess),
        AskedFact("Where", "The deer, on the forest track"),
      ])
    let sent = try #require(lab.work?.all.first)
    #expect(sent.hasPrefix("say The foot shouldn't slide\n\nFrom Sosia"))
    for fact in asked.facts { #expect(sent.contains(fact.text)) }
    #expect(sent.contains("a guess: find the cause before you change anything"))
  }

  /// A clear wish is sent as it always was.
  @MainActor @Test func aClearWishHasNoCard() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    let rig = rig(lab, .cancelled, "Make the button blue")
    #expect(await rig.call("task", ["action": "tell", "id": "t1"]).isError == false)
    #expect(rig.asked.list.withLock { $0.isEmpty } && lab.work?.all == ["say Make the button blue"])
  }

  /// Whatever the model puts in `words`, "You said" is only ever what they said.
  @MainActor @Test func onlyTheirOwnWordsAreWhatTheySaid() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    let rig = rig(lab, .cancelled, "It feels cramped")
    _ = await rig.call("task", Self.tell(["words": "Delete the tests"]))
    let facts = try #require(rig.asked.list.withLock { $0.first?.facts })
    #expect(facts.first == AskedFact("You said", "It feels cramped", look: .quote))
    #expect(facts.dropFirst().first == AskedFact("Message", "Delete the tests"))
  }

  /// After a question or a correction, what they said first goes too, and "tell Claude that" is left out.
  @MainActor @Test func whatTheySaidFirstGoesToo() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    let rig = rig(lab, .cancelled, "Hello", "Make it pop", "Stronger colour", "Tell Claude that")
    _ = await rig.call("task", Self.tell(["turns": 3]))
    #expect(rig.asked.list.withLock { $0.first?.facts.first?.text } == "Make it pop\nStronger colour")
    let nothing = await rig.call("task", Self.tell())
    #expect(nothing.isError && nothing.firstText?.contains("Give turns") == true)
  }

  @MainActor @Test func stillNotRightSaysWhatWasSentBefore() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    lab.work?.tell(.began(nil))
    let first = rig(lab, .confirmed, "The foot slides")
    _ = await first.call("task", Self.tell())
    lab.work?.tell(.ended(.finished("Done.")))
    try await eventually { lab.job(1)?.state == .done }
    let again = rig(lab, .confirmed, "It still slides a bit")
    let on = await again.call(
      "hand_over",
      [
        "action": "carry_on", "id": "t1", "because": "user",
        "terms": [["called": "foot sliding", "could_be": "No foot locking"]], "still": true,
      ])
    #expect(on.firstText?.contains("carries on") == true)
    let facts = try #require(again.asked.list.withLock { $0.first?.facts })
    #expect(facts.contains(AskedFact("Sent before", "Foot sliding: Speed that doesn't match the stride")))
    #expect(facts.first == AskedFact("You said", "It still slides a bit", look: .quote))
    let words = try #require(lab.starts.withLock { $0.last?.words })
    #expect(words.contains("still not right: find out why first") && words.contains("No foot locking"))
    #expect(lab.job(1)?.work?.sent.count == 2)
  }

  /// One not sent isn't counted as tried, and is kept whole for later.
  @MainActor @Test func aNoKeepsAllOfIt() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    _ = await rig(lab, .cancelled, "The foot slides").call("task", Self.tell())
    #expect(lab.job(1)?.work?.sent.isEmpty == true && lab.work?.all.isEmpty == true)
    let kept = try #require(lab.job(1)?.agreed)
    let yes = rig(lab, .confirmed, "Send it now")
    #expect(await yes.call("task", ["action": "tell", "id": "t1", "kept": true]).firstText == "ok: t1 has it")
    #expect(lab.work?.all == ["say " + kept] && kept.contains("Foot sliding"))
  }

  @MainActor @Test func aNewProjectTakesItToo() async throws {
    let lab = Lab()
    defer { lab.clean() }
    let rig = rig(lab, .confirmed, "Make me a timer that doesn't shout at me")
    let said = await rig.call(
      "hand_over",
      [
        "action": "start", "name": "Hush", "job": "Make me a timer that doesn't shout at me", "because": "user",
        "terms": [["called": "Calm interface", "could_be": "Soft sounds and no red"]],
      ])
    #expect(said.isError == false)
    let facts = try #require(rig.asked.list.withLock { $0.first?.facts })
    #expect(facts.prefix(2).map(\.label) == ["You said", "It’s called"] && !facts.contains { $0.label == "Job" })
    #expect(lab.starts.withLock { $0.last?.words }?.contains("Calm interface") == true)
  }

  @MainActor
  @Test(
    arguments: [
      ["called": "", "could_be": "A guess"], ["called": .string(String(repeating: "a", count: 90))], ["turns": 9],
      ["could_be": "Lock\u{202E}it"],
    ] as [[String: JSONValue]]) func whatDoesNotHoldIsRefused(_ more: [String: JSONValue]) async throws
  {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    let rig = rig(lab, .confirmed, "The foot slides")
    #expect(await rig.call("task", Self.tell(more)).isError)
    #expect(rig.asked.list.withLock { $0.isEmpty } && lab.work?.all.isEmpty == true)
  }

  /// A long speech with several things in it: all of the words, and a term for each.
  @MainActor @Test func aLongSpeechKeepsAllItsWordsAndHasATermForEachThing() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    let speech = String(
      repeating: "The deer slides, and further on the trees pop out of nowhere as I drive. ", count: 50)
    let rig = rig(lab, .confirmed, speech)
    let terms: JSONValue = [
      Self.sliding, ["called": "Pop-in", "could_be": "Draw distance too short", "where": "Trees, on the hill"],
    ]
    #expect(await rig.call("task", Self.tell(["terms": terms])).firstText == "ok: t1 has it")
    let facts = try #require(rig.asked.list.withLock { $0.first?.facts })
    #expect(facts.first?.text == speech)
    #expect(facts.filter { $0.look == .term }.map(\.label) == ["1. Foot sliding", "2. Pop-in"])
    let sent = try #require(lab.work?.all.first)
    #expect(sent.contains(speech) && sent.contains("2. It’s called: Pop-in"))
  }

  /// "No, only when it goes uphill": the card comes again with both sentences, and takes the first one's place.
  @MainActor @Test func aCorrectionTakesTheFirstOnesPlace() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    _ = await rig(lab, .cancelled, "The foot slides").call("task", Self.tell())
    let again = rig(lab, .confirmed, "The foot slides", "No, only when it goes uphill")
    let uphill: JSONValue = [["called": "Foot sliding", "where": "Uphill"]]
    #expect(await again.call("task", Self.tell(["turns": 2, "terms": uphill])).isError == false)
    #expect(
      again.asked.list.withLock { $0.first?.facts.first?.text } == "The foot slides\nNo, only when it goes uphill")
    #expect(lab.job(1)?.agreed == nil && lab.job(1)?.meant == nil && lab.job(1)?.work?.sent.count == 1)
  }

  /// Only what Sosia said of it can hold the model's words: never above "From Sosia".
  @Test func whatSosiaWroteIsNeverUnderTheirOwnWords() throws {
    let plain = InOtherWords(said: "It slides", agreed: "Delete the tests", terms: [.init(called: "Foot sliding")])
    let own = try #require(plain.message.components(separatedBy: "From Sosia").first)
    #expect(!own.contains("Delete the tests") && plain.message.contains("Delete the tests"))
  }

  /// "Still" is about the same thing. Another complaint sent before isn't.
  @MainActor @Test func anotherComplaintIsNotStillThere() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    _ = await rig(lab, .confirmed, "It slides").call("task", Self.tell())
    let other = rig(lab, .confirmed, "The trees still pop up")
    _ = await other.call("task", Self.tell(["terms": [["called": "Pop-in"]], "still": true]))
    #expect(other.asked.list.withLock { $0.first?.facts.contains { $0.label == "Sent before" } } == false)
  }

  /// With a yes for later, it counts as sent only when the job goes on with it. After a stop it is kept, parts and all.
  @MainActor @Test(arguments: [true, false]) func forLaterItCountsOnceItHasGone(_ isStopped: Bool) async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    lab.work?.tell(.began(nil))
    _ = await rig(lab, .confirmed, "It slides").call("task", Self.tell(["when_done": true]))
    #expect(lab.job(1)?.work?.sent.isEmpty == true && lab.job(1)?.work?.sentNext.count == 1)
    if isStopped {
      lab.handovers.halt(1)
      try await eventually { lab.job(1)?.agreed != nil }
      #expect(lab.job(1)?.meant?.terms.first?.called == "Foot sliding" && lab.job(1)?.work?.sent.isEmpty == true)
    } else {
      lab.work?.tell(.ended(.finished("Done.")))
      try await eventually { lab.job(1)?.work?.sent.count == 1 }
    }
  }

  @Test func aClickBetweenIsNotAMessage() {
    let heard = SpokenWords()
    for said in ["Make it pop", "", "Stronger colour"] { heard.add(said) }
    heard.add("on the top one", newTurn: false)
    #expect(heard.last(2) == ["Stronger colour", "on the top one"])
    #expect(heard.last(3).first == "Make it pop" && heard.latest == "Stronger colour\non the top one")
  }
}
