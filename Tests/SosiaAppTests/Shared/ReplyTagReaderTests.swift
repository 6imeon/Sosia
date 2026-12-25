import Testing

@testable import SosiaApp

@Suite struct ReplyTagReaderTests {
  /// Reads `parts` one after another and joins neighbouring pieces, so how the text was cut doesn't show.
  private func read(_ parts: [String]) -> [ReplyTagReader.Piece] {
    var reader = ReplyTagReader()
    var all: [ReplyTagReader.Piece] = []
    for piece in parts.flatMap({ reader.read($0) }) + reader.end() {
      switch (all.last, piece) {
      case (.say(let a), .say(let b)): all[all.count - 1] = .say(a + b)
      case (.note(.words(let a)), .note(.words(let b))): all[all.count - 1] = .note(.words(a + b))
      case (.card(.words(let a)), .card(.words(let b))): all[all.count - 1] = .card(.words(a + b))
      default: all.append(piece)
      }
    }
    return all
  }

  static let reply = "Sure. <note at=\"e14\" name='a b'># Tips\n- 1 < 2\n- </no> way</note> Anything else?"
  static let pieces: [ReplyTagReader.Piece] = [
    .say("Sure. "), .note(.open(["at": "e14", "name": "a b"])), .note(.words("# Tips\n- 1 < 2\n- </no> way")),
    .note(.close), .say(" Anything else?"),
  ]

  @Test func aNoteIsTakenOutOfTheReply() { #expect(read([Self.reply]) == Self.pieces) }

  @Test func aWidgetIsTakenOutOfTheReplyHoweverItIsCut() {
    let reply = "Here.<card># A\n| 1 < 2 | b\n</card><card weather=\"London\" day='tomorrow' /> <note>x</note>Bye"
    let pieces: [ReplyTagReader.Piece] = [
      .say("Here."), .card(.open([:])), .card(.words("# A\n| 1 < 2 | b\n")), .card(.close),
      .card(.open(["weather": "London", "day": "tomorrow"])), .card(.close), .say(" "), .note(.open([:])),
      .note(.words("x")), .note(.close), .say("Bye"),
    ]
    for at in 0...reply.count { #expect(read([String(reply.prefix(at)), String(reply.dropFirst(at))]) == pieces) }
  }

  /// The model forgets the "/", closes a tag that needs no closing, or stops one character short.
  @Test func aLiveWidgetIsForgiving() {
    let pieces: [ReplyTagReader.Piece] = [.card(.open(["money": "250 GBP EUR"])), .card(.close)]
    #expect(read(["<card money=\"250 GBP EUR\">"]) == pieces)
    #expect(read(["<card money=\"250 GBP EUR\"></card>"]) == pieces)
    #expect(read(["<card money=\"250 GBP EUR\"/"]) == pieces)
    #expect(read(["a <cardigan> </card b"]) == [.say("a <cardigan> </card b")])
  }

  @Test func howTheReplyIsCutMakesNoDifference() {
    for at in 0...Self.reply.count {
      #expect(read([String(Self.reply.prefix(at)), String(Self.reply.dropFirst(at))]) == Self.pieces)
    }
    #expect(read(Self.reply.map(String.init)) == Self.pieces)
  }

  @Test func wordsComeAsSoonAsTheyCannotBeATag() {
    var reader = ReplyTagReader()
    #expect(reader.read("One <") == [.say("One ")])
    #expect(reader.read("no") == [])
    #expect(reader.read("w") == [.say("<now")])
    #expect(reader.read("<note>Hi the") == [.note(.open([:])), .note(.words("Hi the"))])
    #expect(reader.isOpen)
  }

  @Test func onlyTheNoteTagCounts() {
    #expect(read(["a <notebook> b < c <b>d</b>"]) == [.say("a <notebook> b < c <b>d</b>")])
    #expect(read(["<NOTE>Hi</Note>"]) == [.note(.open([:])), .note(.words("Hi")), .note(.close)])
    #expect(read(["<<note>Hi</note>"]) == [.say("<"), .note(.open([:])), .note(.words("Hi")), .note(.close)])
  }

  @Test func aNoteLeftOpenClosesWithTheReply() {
    #expect(read(["<note>Half a no"]) == [.note(.open([:])), .note(.words("Half a no")), .note(.close)])
    #expect(read(["<note>Half</no"]) == [.note(.open([:])), .note(.words("Half")), .note(.close)])
    #expect(read(["<note at=\"e1"]) == [])
    #expect(read(["so x <not"]) == [.say("so x <not")])
    #expect(read(["<note/>Hi"]) == [.say("Hi")])
  }

  @Test func aBrokenTagIsShownNeverSaid() {
    let pieces = read(["<note at=\"" + String(repeating: "x", count: 2000)])
    #expect(pieces.first == .note(.open([:])))
    #expect(!pieces.contains { if case .say = $0 { true } else { false } })
    // A quote left open doesn't take the note with it.
    #expect(read(["<note at=\"e1>Hi</note>"]) == [.note(.open(["at": "e1"])), .note(.words("Hi")), .note(.close)])
  }

  @Test func attributesAreReadLoosely() {
    #expect(
      ReplyTagReader.attributes(" at = e3 Size='small' sticky=\"false\" bare / x=") == [
        "at": "e3", "size": "small", "sticky": "false", "x": "",
      ])
  }
}
