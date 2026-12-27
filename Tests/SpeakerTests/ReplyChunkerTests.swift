// Ported from Spark: backend/tests/Spark.App.Tests/Voice/ReplyChunkerTests.cs. The names in Spark's examples are
// replaced with neutral ones that exercise the same rules.
import Testing

@testable import Speaker

@Suite struct ReplyChunkerTests {
  // Pushes each piece, then ends the message; returns every chunk in order.
  private func chunks(_ pieces: String...) -> [String] { chunks(pieces) }

  private func chunks(_ pieces: [String]) -> [String] {
    var chunker = ReplyChunker()
    var chunks: [String] = []
    for piece in pieces { chunks += chunker.push(piece) }
    chunks += chunker.flush()
    return chunks
  }

  private func oneByOne(_ text: String) -> [String] { text.map { String($0) } }

  private func repeated(_ text: String, _ count: Int) -> [String] { Array(repeating: text, count: count) }

  @Test func theFirstClauseIsSpokenAsSoonAsItHasFourWords() {
    var chunker = ReplyChunker()

    let first = chunker.push("Sure, your next meeting with Blue Harbour is at 15:30, ")
    let rest = chunker.push("on Thursday 23 October.") + chunker.flush()

    #expect(first == ["Sure, your next meeting with Blue Harbour is at 15:30,"])
    #expect(rest == ["on Thursday 23 October."])
  }

  @Test func fourWordsMakeAFirstClauseAndThreeDont() {
    #expect(chunks("One two three four, five.") == ["One two three four,", "five."])
    #expect(chunks("One two three, four five.") == ["One two three, four five."])
  }

  @Test func aCommaInsideANumberIsntAClause() {
    #expect(
      chunks("We sent 1,000 invitations to clients, and 900 replied.")
        == ["We sent 1,000 invitations to clients,", "and 900 replied."])
  }

  @Test(arguments: [
    ("Your next meeting; with Blue Harbour.", "Your next meeting; with Blue Harbour."),
    ("Your next meeting is: with Blue Harbour.", "Your next meeting is:"),
    ("Your next meeting — with Blue Harbour — is at three.", "Your next meeting — with Blue Harbour —"),
    ("We need about 2 – 3 days, maybe more.", "We need about 2 – 3 days,"),
    ("We need about two – three days.", "We need about two –"),
  ])
  func eachClauseMarkEndsAFirstClauseButADashBetweenNumbersDoesnt(text: String, first: String) {
    #expect(chunks(text).first == first)
  }

  @Test func aFirstSentenceThatComesSoonerIsTheFirstChunk() {
    #expect(
      chunks("Yes. Your next meeting with Blue Harbour, at three, is long.")
        == ["Yes.", "Your next meeting with Blue Harbour, at three, is long."])
  }

  @Test func onlyTheTurnsFirstChunkIsCutAtAClause() {
    #expect(
      chunks("First sentence here. Then one, two, three, four, five, six.")
        == ["First sentence here.", "Then one, two, three, four, five, six."])
  }

  @Test func theWordsBeforeAToolCallAreFlushedAndTheTurnGoesOnWithoutTheFirstClauseRule() {
    var chunker = ReplyChunker()

    let held = chunker.push("Let me check your calendar")
    let flushed = chunker.flush()
    let after = chunker.push("Your next meeting with Blue Harbour, at three, is long. ")

    #expect(held.isEmpty)
    #expect(flushed == ["Let me check your calendar"])
    #expect(after == ["Your next meeting with Blue Harbour, at three, is long."])
  }

  @Test func sentencesEndAtStopsMarksAndLineBreaks() {
    #expect(
      chunks("Hello. Really? Yes! Wait… A line\nAnother \"quoted.\" Done.")
        == ["Hello.", "Really?", "Yes!", "Wait…", "A line", "Another \"quoted.\"", "Done."])
  }

  @Test func aSentenceEndWaitsForTheSpaceAfterIt() {
    var chunker = ReplyChunker()

    #expect(chunker.push("Hello.").isEmpty)
    #expect(chunker.push("5 times over").isEmpty)  // "Hello.5" wasn't a sentence end
    #expect(chunker.push(". ") == ["Hello.5 times over."])
  }

  @Test(arguments: [
    ("Hello. Dr. Smith joins at 3 p.m. today. Then lunch.", "Dr. Smith joins at 3 p.m. today.", "Then lunch."),
    ("Hello. Bring something, e.g. a laptop. Thanks.", "Bring something, e.g. a laptop.", "Thanks."),
    ("Hello. Tea, coffee, etc. Then lunch.", "Tea, coffee, etc.", "Then lunch."),
    ("Hello. It's at 3 p.m. Then lunch.", "It's at 3 p.m.", "Then lunch."),
    ("Hello. Room No. 5 is free. Thanks.", "Room No. 5 is free.", "Thanks."),
    ("Hello. On Thu. 23 Oct. at noon. Thanks.", "On Thu. 23 Oct. at noon.", "Thanks."),
    ("Hello. Lunch with Rising Sun. Then a call.", "Lunch with Rising Sun.", "Then a call."),
    ("Hello. Ask J. Smith first. Thanks.", "Ask J. Smith first.", "Thanks."),
    (
      "Hello. It grew 1.5 times, see bbc.co.uk today. Done.", "It grew 1.5 times, see bbc.co.uk today.", "Done."
    ),
  ])
  func aStopAfterAnAbbreviationInitialOrInsideANumberIsntASentenceEnd(text: String, second: String, third: String) {
    #expect(chunks(text) == ["Hello.", second, third])
  }

  // Sosia's own: "The U.K. system" was cut after "U.K.", so it was said as two sentences.
  @Test(arguments: [
    ("Hello. The U.K. system. Thanks.", ["Hello.", "The U.K. system.", "Thanks."]),
    ("Hello. In the U.S. Senate. Thanks.", ["Hello.", "In the U.S. Senate.", "Thanks."]),
    ("Hello. It left the E.U. The rules changed.", ["Hello.", "It left the E.U.", "The rules changed."]),
    ("Hello. He lives in the U.K.", ["Hello.", "He lives in the U.K."]),
    ("Hello. A Ph.D. student. Thanks.", ["Hello.", "A Ph.D. student.", "Thanks."]),
    ("Hello. On Baker St. in London. Thanks.", ["Hello.", "On Baker St. in London.", "Thanks."]),
    ("Hello. See St. James Park. Thanks.", ["Hello.", "See St. James Park.", "Thanks."]),
    ("Hello. It opens at 9 A.M. Bring a ticket.", ["Hello.", "It opens at 9 A.M.", "Bring a ticket."]),
    ("Hello. See p. 12 and fig. 3. Thanks.", ["Hello.", "See p. 12 and fig. 3.", "Thanks."]),
  ])
  func initialsAndAbbreviationsBeforeNamesDontEndASentence(text: String, expected: [String]) {
    #expect(chunks(text) == expected)
    #expect(chunks(oneByOne(text)) == expected)
  }

  @Test func aListsNumbersArentSentenceEnds() {
    #expect(
      chunks("Your day:\n1. Draft the brief.\n2. Send it to Sam.")
        == ["Your day:", "1. Draft the brief.", "2. Send it to Sam."])
  }

  @Test func eachListItemIsAChunk() {
    #expect(
      chunks("- Blue Harbour at 10:00\n- Maple Wood at 14:30") == ["- Blue Harbour at 10:00", "- Maple Wood at 14:30"])
  }

  @Test func whitespaceIsNormalisedAndARuleOrEmojiAloneSaysNothing() {
    #expect(chunks("Hello   there,\t  friend.\n\n---\n🎉\n\nBye.") == ["Hello there, friend.", "Bye."])
  }

  @Test func aSentenceOf300CharactersIsOneChunkAndOneOf301IsCutAtItsLastSpaceWithin300() {
    let s300 = repeated("word", 60).joined(separator: " ") + "."
    let s301 = "x" + s300

    #expect(chunks("Hello. \(s300) Next.") == ["Hello.", s300, "Next."])
    #expect(chunks("Hello. \(s301) Next.") == ["Hello.", String(s301.prefix(295)), "word.", "Next."])
  }

  @Test func aLongSentenceIsNeverCutInsideAWord() {
    let words = (0..<150).map { String(repeating: "w", count: 1 + $0 % 9) }
    let sentence = words.joined(separator: " ") + "."

    let chunks = Array(chunks(oneByOne("Hello. \(sentence)")).dropFirst())

    #expect(chunks.allSatisfy { (1...ReplyChunker.maxChunk).contains($0.utf16.count) })
    #expect(chunks.joined(separator: " ") == sentence)
  }

  @Test func aWordLongerThanTheLimitIsKeptWhole() {
    let long = String(repeating: "x", count: 400)
    #expect(chunks("Hello. \(long) end.") == ["Hello.", long, "end."])
  }

  @Test func aCodeBlockSplitAcrossPushesIsOneChunkOnceClosed() {
    var chunker = ReplyChunker()

    let intro = chunker.push("Here you go:\n``")
    let open = chunker.push("`python\nprint(1)\n``")
    let closed = chunker.push("`\nThat's it.")
    let rest = chunker.flush()

    #expect(intro == ["Here you go:"])
    #expect(open.isEmpty)
    #expect(closed == ["```python\nprint(1)\n```"])
    #expect(rest == ["That's it."])
    #expect(Speakable.from(closed[0]) == Speakable.codeBlockOnScreen)
  }

  @Test func anUnclosedCodeBlockIsFlushedWhole() {
    #expect(chunks("Run:\n```sh\nls -la\necho done.") == ["Run:", "```sh\nls -la\necho done."])
  }

  @Test func aTableIsOneChunkOnceTheLineAfterItShowsItHasEnded() {
    var chunker = ReplyChunker()
    let lines = ["Your fees:\n", "| Item | Fee |\n", "|---|---|\n", "| Brief | £1,250 |\n", "| Design | £900 |\n"]

    let pushed = lines.map { chunker.push($0) }
    let ended = chunker.push("\nAnything else?")
    let rest = chunker.flush()

    #expect(pushed[0] == ["Your fees:"])
    #expect(pushed.dropFirst().allSatisfy { $0.isEmpty })
    #expect(ended == ["| Item | Fee |\n|---|---|\n| Brief | £1,250 |\n| Design | £900 |"])
    #expect(rest == ["Anything else?"])
    #expect(Speakable.from(ended[0]) == Speakable.tableOnScreen)
  }

  @Test func aTableWithoutEdgePipesOrAtAMessagesEndIsOneChunk() {
    #expect(chunks("Item | Fee\n--- | ---\nBrief | £5") == ["Item | Fee\n--- | ---\nBrief | £5"])
    #expect(chunks("Fees:\n| a | b |\n| c | d |") == ["Fees:", "| a | b |\n| c | d |"])
  }

  @Test func aLineWithAPipeThatStartsNoTableIsText() {
    #expect(chunks("Choose A | B.\nThen go.") == ["Choose A | B.", "Then go."])
  }

  @Test func after1500CharactersTheRestIsOnScreenOnceAndThenNothing() {
    // Twenty sentences of exactly 100 characters: fifteen fit, the sixteenth would pass 1,500.
    let sentence = String(repeating: "a", count: 99) + "."
    var chunker = ReplyChunker()

    let spoken = chunker.push(repeated(sentence, 20).joined(separator: " ") + " ")
    let later = chunker.push("More words. And more. ")
    let flushed = chunker.flush()

    #expect(spoken == repeated(sentence, 15) + [ReplyChunker.restOnScreen])
    #expect(later.isEmpty)
    #expect(flushed.isEmpty)
  }

  /// Not in Spark (plan 100): a long story drawn as it is told is said to its end, and a long written reply still isn't.
  @Test func aDrawingsSentencesNeverRunOut() {
    let sentence = String(repeating: "a", count: 99) + "."
    var chunker = ReplyChunker()
    #expect(chunker.push(repeated(sentence, 14).joined(separator: " ") + " ") == repeated(sentence, 14))
    for _ in 0..<40 { #expect(chunker.sentence(sentence) == [sentence]) }
    // The words around it have what was left to them, no more and no less.
    #expect(chunker.push(repeated(sentence, 3).joined(separator: " ")) == [sentence, ReplyChunker.restOnScreen])
    #expect(chunker.sentence(sentence) == [sentence])
    #expect(chunker.push("More. ").isEmpty)
  }

  @Test func aReplyOfExactly1500CharactersIsSpokenWhole() {
    let sentence = String(repeating: "a", count: 99) + "."

    #expect(chunks(repeated(sentence, 15).joined(separator: " ")) == repeated(sentence, 15))
  }

  @Test func aCodeBlockCostsOnlyItsSentence() {
    let code = repeated("let total = items.reduce((sum, item) => sum + item.fee, 0);", 40).joined(separator: "\n")

    let chunks = chunks("Hello.\n```js\n\(code)\n```\nBye.")

    #expect(chunks.count == 3)
    #expect(chunks.last == "Bye.")
  }

  @Test(arguments: [
    "Sure, your next meeting with Blue Harbour is at 15:30 on Thursday 23 October. After that, you're free.\n\nHere's the week:\n| Day | Meetings |\n|---|---|\n| Mon | 3 |\n| Tue | 1 |\n\nAnything else?",
    "Your day:\n1. Draft the brief, e.g. for Dr. Smith.\n2. Send it at 3 p.m. Then relax.\n\n```bash\necho hi\n```\nDone, etc. Bye!",
    "We sent 1,000 invitations — about 2 – 3 a day; 900 replied… That's 90%. The rest are on screen.",
  ])
  func chunksAreTheSameHoweverTheTextArrives(text: String) {
    #expect(chunks(text) == chunks(oneByOne(text)))
  }
}
