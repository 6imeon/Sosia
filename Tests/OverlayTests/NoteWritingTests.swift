import AppKit
import Testing

@testable import Overlay

/// Notes that write themselves (plan 54): their words' places, their pace and the card.
@MainActor
@Suite struct NoteWritingTests {
  nonisolated static let text = """
    # Fly it further
    - Fold every crease sharp and even so both wings match.
    - Add weight to the nose with extra folds or a paperclip.

    That is all.
    """

  // MARK: Words

  @Test func linesAreTitlesItemsOrPlain() {
    #expect(
      NoteText.paragraphs(" # Plan\n- one\n  * two\n\n\n• three\n-not this\n- \n#\nEnd ") == [
        .init(kind: .title, text: "Plan"), .init(kind: .item, text: "one"), .init(kind: .item, text: "two"),
        .init(kind: .item, text: "three", spaced: true), .init(kind: .plain, text: "-not this"),
        .init(kind: .plain, text: "End"),
      ])
  }

  @Test func onlyWholeWordsShowWhileWriting() {
    #expect(NoteText.whole("Fold every cre") == "Fold every ")
    #expect(NoteText.whole("Fold") == "")
    #expect(NoteText.whole("Fold\n- ") == "Fold\n- ")
    // No spaces between words: every character can show.
    #expect(NoteText.whole("折り紙を") == "折り紙を")
  }

  /// The promise the card rests on: a word on screen never moves when more come.
  @Test(arguments: [
    text, "Répondre 👩‍👩‍👧 à Sam — then https://example.com/a/very/long/address/that/must/break/somewhere ok",
    "折り紙の飛行機をもっと遠くまで飛ばすには、翼を左右対称に折ります。先端を重くします。",
  ])
  func wordsNeverMoveAsMoreArrive(text: String) {
    let last = NoteText(ScreenNote(text: text))
    for end in text.indices {
      let part = NoteText(ScreenNote(text: NoteText.whole(String(text[..<end]))))
      #expect(part.words.count <= last.words.count)
      for (word, final) in zip(part.words, last.words) where !word.isSame(as: final) {
        // Only where a script has no spaces can the last few characters still join the next ones.
        #expect(word.start == part.words.last?.start, "\(word.text) → \(final.text)")
      }
    }
  }

  @Test func aCardHoldsItsWords() {
    let note = NoteText(ScreenNote(text: Self.text))
    #expect(note.size.width <= 360)
    for word in note.words {
      #expect(word.at.x + word.width <= note.size.width - 15 && word.at.y + word.descent <= note.size.height)
      #expect(word.box.width <= note.size.width && word.box.height <= note.size.height)
    }
    // 25 pt of padding, 23 a line and 3 between.
    #expect(NoteText(ScreenNote(text: "One")).size.height == 48)
    #expect(NoteText(ScreenNote(text: "One\nTwo")).size.height == 74)
  }

  @Test func aRightToLeftLineStaysWhole() {
    #expect(NoteText(ScreenNote(text: "שלום לכולם")).words.count == 1)
  }

  @Test func aWordHasAPicture() throws {
    let word = try #require(NoteText(ScreenNote(text: "Fold")).words.first)
    let picture = try #require(NoteText.picture(of: word, ink: .init(0xFFFFFF), scale: 2))
    #expect(picture.image.width == Int(picture.frame.width * 2))
    #expect(picture.frame.minX <= word.at.x && picture.frame.maxX >= word.at.x + word.width)
  }

  // MARK: Pace

  @Test func theFirstLetterWaitsForNothingAndTheTailIsShort() {
    var pacer = NotePacer()
    pacer.step(dt: 0, ready: 40, ended: false)
    #expect(pacer.shown == 0)
    for _ in 0..<26 { pacer.step(dt: 1.0 / 60, ready: 600, ended: true) }
    // 0.42 s and a frame.
    #expect(pacer.shown == 600)
  }

  @Test func aGapBetweenBurstsIsCovered() {
    var pacer = NotePacer()
    // Forty letters land, then nothing for a third of a second: the words are still going.
    for _ in 0..<20 { pacer.step(dt: 1.0 / 60, ready: 40, ended: false) }
    #expect(pacer.shown > 15 && pacer.shown < 40)
    for _ in 0..<60 { pacer.step(dt: 1.0 / 60, ready: 40, ended: false) }
    #expect(pacer.shown == 40)
  }

  @Test func theCardsEdgeNeverOvershoots() {
    for dt in [1.0 / 120, 1.0 / 60, 0.1] {
      var edge = NoteSpring(40)
      edge.target = 200
      var last: CGFloat = 40
      for _ in 0..<120 {
        edge.step(dt: dt)
        #expect(edge.value >= last && edge.value <= 200)
        last = edge.value
      }
      #expect(edge.settled)
    }
  }

  // MARK: The card

  private func content(_ text: String, open: Bool, points: CGFloat? = nil, still: Bool = false) -> NoteCard.Content {
    let note = ScreenNote(text: text, style: MarkTextStyle(points: points))
    return NoteCard.Content(
      note: note, look: note.look(auto: .dark), room: 1000, isOpen: open, theme: .day,
      display: DisplayOptions(reduceMotion: still))
  }

  private func finish(_ card: NoteCard) -> Double {
    var time = 0.0
    while !card.isDone, time < 5 {
      card.step(dt: 1.0 / 60)
      time += 1.0 / 60
    }
    return time
  }

  @Test func aCardOpensAtItsFirstWordAndGrowsToItsWords() {
    let card = NoteCard(frame: .zero)
    #expect(card.isHidden)
    card.show(content("Fold ", open: true))
    #expect(!card.isHidden && card.shown == 1)
    #expect(card.box == NoteText(ScreenNote(text: "Fold ")).size)
    _ = card.step(dt: 1)
    // More may come: it isn't done.
    #expect(!card.isDone)
    card.show(content(Self.text, open: false))
    #expect(card.shown < NoteText(ScreenNote(text: Self.text)).words.count)
    #expect(finish(card) < 0.8)
    #expect(card.box == NoteText(ScreenNote(text: Self.text)).size)
    #expect(card.shown == NoteText(ScreenNote(text: Self.text)).words.count)
  }

  @Test func aRewriteKeepsTheWordsThatStand() {
    let card = NoteCard(frame: .zero)
    card.show(content("Click Record now please", open: false))
    _ = finish(card)
    card.show(content("Click Record then stop", open: false))
    // The two that stand, and the first new one in its place.
    #expect(card.shown == 3 && !card.isDone)
    _ = finish(card)
    #expect(card.shown == 4)
    // Fewer words, and the same ones bigger, show at once.
    card.show(content("Click", open: false))
    _ = finish(card)
    #expect(card.shown == 1 && card.box == NoteText(ScreenNote(text: "Click")).size)
    card.show(content("Click", open: false, points: 30))
    #expect(card.shown == 1)
  }

  @Test func withReduceMotionTheBoxJumpsAndThereIsNoLight() {
    let card = NoteCard(frame: .zero)
    card.show(content("Fold ", open: true, still: true))
    card.show(content("Fold every crease ", open: false, still: true))
    #expect(!card.isLit && card.drawn == card.box)
    #expect(finish(card) < 0.6 && !card.isLit)
    let moving = NoteCard(frame: .zero)
    moving.show(content("Fold every crease ", open: true))
    #expect(moving.isLit)
  }

  /// A line written right to left is one piece: more of it changes its picture, and doesn't blink it away.
  @Test(arguments: [("שלום ", "שלום לכולם "), ("你好", "你好吗")])
  func moreAtTheEndOfALineStaysUp(first: String, more: String) {
    let card = NoteCard(frame: .zero)
    card.show(content(first, open: true))
    #expect(card.shown == 1)
    card.show(content(more, open: true))
    #expect(card.shown == 1 && card.box == NoteText(ScreenNote(text: more)).size)
  }

  /// Outgrowing the screen makes the words smaller: the ones already up stay up.
  @Test func aSmallerSizeKeepsWhatIsUp() {
    let card = NoteCard(frame: .zero)
    card.show(content("Fold every crease ", open: true, points: 40))
    for _ in 0..<60 { card.step(dt: 1.0 / 60) }
    #expect(card.shown == 3)
    card.show(content("Fold every crease sharp and even ", open: true, points: 30))
    #expect(card.shown >= 3 && card.shown < 6)
  }

  @Test func wordsAddedToAFinishedNoteComeQuickly() {
    let card = NoteCard(frame: .zero)
    card.show(content("Hi", open: false))
    _ = finish(card)
    card.show(content("Hi " + String(repeating: "more words ", count: 40), open: false))
    #expect(finish(card) < 0.8)
  }

  /// Letters Swift and NSString count differently.
  @Test(arguments: ["ஸ்ரீ ராம்", "ශ්‍රී ලංකා", "ខ្មែរ ភាសា", "မြန်မာ က္ခ", "👩‍👩‍👧 🇬🇧 é", " ", "\n", ""])
  func everyScriptIsLaidOutWhole(text: String) {
    let words = NoteText(ScreenNote(text: text)).words
    #expect(words.map(\.text).joined().filter { !$0.isWhitespace } == text.filter { !$0.isWhitespace })
  }

  @Test func theWindowStaysOnItsOwnScreen() {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let small = CGSize(width: 200, height: 48)
    #expect(NotePanel.canvas(for: small, at: CGPoint(x: 100, y: 800), on: screen) == CGSize(width: 360, height: 420))
    #expect(NotePanel.canvas(for: small, at: CGPoint(x: 1200, y: 100), on: screen) == CGSize(width: 240, height: 100))
    #expect(NotePanel.canvas(for: small, at: CGPoint(x: 1300, y: 20), on: screen) == small)
  }

  @Test func aShortCalloutGoesToItsControlsSide() {
    let room = CGRect(x: 100, y: 100, width: 360, height: 71)
    let size = CGSize(width: 120, height: 48)
    let settled = { (anchor: CGRect) in NotePlacer.settled(size, in: room, by: anchor).origin }
    #expect(settled(CGRect(x: 500, y: 110, width: 20, height: 20)) == CGPoint(x: 340, y: 100))
    #expect(settled(CGRect(x: 100, y: 211, width: 20, height: 20)) == CGPoint(x: 100, y: 123))
    #expect(settled(CGRect(x: 20, y: 110, width: 40, height: 20)) == room.origin)
  }

  @Test func voiceOverHearsNoMarks() {
    #expect(NoteText.spoken("# Plan\n- one\n- two") == "Plan\none\ntwo")
  }

  @Test func aLikelyNoteLeavesRoom() {
    let free = NoteMetrics.likely(ScreenNote(text: ""))
    #expect(free == CGSize(width: 360, height: 7 * 23 + 25))
    let callout = NoteMetrics.likely(ScreenNote(text: "", anchor: CGRect(x: 0, y: 0, width: 9, height: 9)))
    #expect(callout.height == 71)
  }

  @Test func asleepNoNoteStarts() {
    let overlay = Overlay()
    #expect(!overlay.startNote(NoteRequest("", tag: MarkTag(id: 1))))
    overlay.writeNote(1, "Hello there")
    #expect(!overlay.endNote(1, "Hello there"))
  }
}
