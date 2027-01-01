import CoreGraphics
import Testing

@testable import Overlay

/// The island, its card and the orb's colour (plans 22 and 56).
@Suite struct QuietIslandTests {
  /// Plans 24 and 56: the orb alone, and under it a pill with the wave, the status, Mute and Stop, whether replies are
  /// spoken or shown.
  @Test(arguments: [true, false])
  func theIslandIsTheOrbOverAPill(quiet: Bool) {
    let model = IslandModel()
    model.quiet = quiet
    model.phase = .listening
    #expect(model.showsPill)
    #expect(model.status == "Listening")
    // Padding 13 and 5, the wave 25 and its gap 9, the words, two gaps of 4, two buttons of 24.
    #expect(
      IslandMetrics.pillWidth("Listening") == 108 + IslandMetrics.textWidth("Listening", IslandMetrics.pillFont))
    #expect(model.width == IslandMetrics.pillWidth("Listening"))
    // The top padding 4, the orb's cell 36, the gap 5 and the pill 32.
    #expect(model.height == 77)
    // A question brings back the island with its ask row.
    model.ask = ConfirmCard(summary: "Send it?", button: "Send", frame: nil)
    #expect(!model.showsPill)
    // The padding 8, the row 40 and the question 44.
    #expect(model.width == 500 && model.height == 92)
  }

  /// Spoken, the wave follows Sosia's voice too, and Stop stands out while there is a voice to stop.
  @Test func theWaveFollowsSosiasVoice() {
    let model = IslandModel()
    model.phase = .speaking
    #expect(model.status == "Speaking" && model.wave == .live && model.isBusy && !model.pillIsLit)
    // Muted is about the owner's microphone.
    model.muted = true
    #expect(model.status == "Speaking" && model.wave == .live)
    model.phase = .listening
    #expect(model.status == "Muted" && model.wave == .flat && !model.isBusy)
    model.phase = .working
    #expect(model.status == "Thinking" && model.wave == .flat && model.pillIsLit)
  }

  @Test func thePillSaysThinkingUntilATool() {
    let model = IslandModel()
    model.quiet = true
    model.phase = .working
    #expect(model.status == "Thinking")
    model.step = "Looking at the board"
    #expect(model.status == "Looking at the board")
    model.step = "Reading every review on the page"
    #expect(model.status.count == 24 && model.status.hasSuffix("…"))
  }

  /// Plan 56: the pill says what the reply's note is doing, and its light and wave follow.
  @Test func thePillFollowsTheReply() {
    let model = IslandModel()
    model.quiet = true
    model.phase = .working
    #expect(model.pillIsLit && model.wave == .flat)
    model.replying = true
    // The light is round the note while it is written.
    #expect(model.status == "Replying" && !model.pillIsLit)
    model.replying = false
    model.asking = true
    #expect(model.status == "Thinking")
    model.phase = .listening
    #expect(model.status == "Waiting for your answer" && model.wave == .live)
    // The owner speaks while a reply is written: Sosia is hearing them.
    model.replying = true
    model.phase = .hearing
    #expect(model.status == "Listening" && model.wave == .live)
    model.replying = false
    model.muted = true
    #expect(model.status == "Muted" && model.wave == .flat)
    model.muted = false
    model.display.reduceMotion = true
    #expect(model.wave == .still)
    model.phase = .working
    #expect(!model.pillIsLit)
  }

  /// A step the owner is to do says what it is (plan 118). A question for Return doesn't, nor a step of Sosia's own that is
  /// worded like one.
  @Test func theOwnersTurnSaysWhatFor() {
    let model = IslandModel()
    (model.phase, model.isOwnersStep) = (.waiting, true)
    model.step = OverlayPhase.yourTurn(for: "")
    #expect(model.status == "Your turn")
    model.step = OverlayPhase.yourTurn(for: "click\n Allow access")
    #expect(model.status == "Your turn: click Allow access")
    let room = Tokens.Pill.ownersLimit
    model.step = OverlayPhase.yourTurn(for: "click the record button at the top of the window")
    #expect(model.status == "Your turn: click the record button at…" && model.status.count <= room)
    #expect(OverlayPhase.yourTurn(for: String(repeating: "x", count: 80)).count == room)
    // As wide as it gets, the screen it is limited to named before it: no wider than the island with a question.
    model.fenceTag = "Screen 2 only"
    #expect(model.status.hasPrefix("Screen 2 only · Your turn: click") && model.width <= Tokens.Island.askWidth)
    model.fenceTag = nil

    model.ask = ConfirmCard(summary: "Send it?", button: "Send", frame: nil)
    #expect(model.label == "Waiting for you")
    model.ask = nil
    (model.step, model.isOwnersStep) = ("Your turn to shine", false)
    #expect(model.status == "Waiting for you")
    // Its own steps keep their room.
    model.phase = .working
    model.step = "Your turn: reading every review on the page"
    #expect(model.status.count == Tokens.Pill.statusLimit)
  }

  @Test func aCutKeepsWholeWords() {
    #expect(IslandMetrics.cutAtWord("one two", to: 7) == "one two")
    #expect(IslandMetrics.cutAtWord("one two three", to: 8) == "one two…")
    #expect(IslandMetrics.cutAtWord("one, two three", to: 8) == "one…")
    #expect(IslandMetrics.cutAtWord("one two", to: 4) == "one…")
    #expect(IslandMetrics.cutAtWord("abcdefgh", to: 4) == "abc…")
  }

  @Test func noticesGoInACardUnderTheIsland() throws {
    let model = IslandModel()
    model.quiet = true
    model.caption = Caption(.sosia, "It's 9:14 pm in Tokyo.")
    let width = model.width
    let card = try #require(model.cardSize)
    let size = model.groupSize
    #expect(size.height == model.height + Tokens.Island.cardGap + card.height)
    #expect(size.width == max(width, card.width))
    // It stays under a question, too.
    model.ask = ConfirmCard(summary: "Send it?", button: "Send", frame: nil)
    #expect(model.groupSize == CGSize(width: 500, height: 92 + Tokens.Island.cardGap + card.height))
  }

  @Test func theCardFitsShortWordsAndWrapsLongOnes() {
    let short = IslandMetrics.card("Canberra.", question: false)
    #expect(short.width < 200)
    let long = IslandMetrics.card(String(repeating: "The answer runs on and on. ", count: 8), question: false)
    #expect(long.width == Tokens.Card.maxWidth)
    #expect(long.height > short.height * 2)
    let huge = IslandMetrics.card(String(repeating: "Far too many words here. ", count: 80), question: false)
    let line = IslandMetrics.cardFont.ascender - IslandMetrics.cardFont.descender + IslandMetrics.cardFont.leading
    #expect(huge.height <= CGFloat(Tokens.Card.maxLines) * (line.rounded(.up) + 3) + 24 + 1)
  }

  @Test func aQuestionHasRoomForItsBadge() {
    let plain = IslandMetrics.card("Start a new one", question: false)
    let asked = IslandMetrics.card("Start a new one?", question: true)
    #expect(asked.width > plain.width + Tokens.Card.badge)
  }

  @Test(arguments: [
    ("Start a new one?", true), ("Shall I send it?\u{201D}", true), ("(Work or personal?)", true),
    ("Done.", false), ("What? No, it's fine.", false), ("", false),
  ])
  func aQuestionEndsWithAQuestionMark(text: String, question: Bool) {
    #expect(Caption.looksLikeQuestion(text) == question)
    #expect(Caption(.sosia, text).isQuestion == question)
  }

  @Test func theUsersWordsAreNeverAQuestionCard() {
    #expect(!Caption(.you, "Is it over?").isQuestion)
  }

  @Test func blueLeavesTheThemeAsItIs() {
    #expect(Theme.day.tinted(.blue) == Theme.day)
    #expect(Theme.night.tinted(.blue) == Theme.night)
  }

  @Test(arguments: OrbColour.allCases)
  func eachColourKeepsTheOrbsBrightness(colour: OrbColour) {
    for theme in [Theme.day, Theme.night] {
      let tinted = theme.tinted(colour)
      let dimming = colour.brightness(night: theme.isNight)
      for (before, after) in [(theme.deep, tinted.deep), (theme.body, tinted.body), (theme.glow, tinted.glow)] {
        #expect(abs(HSB(before).brightness * dimming - HSB(after).brightness) < 0.001)
        #expect(after.alpha == before.alpha)
      }
      // Only the orb's colours change.
      #expect(tinted.ink == theme.ink && tinted.glass == theme.glass)
    }
  }

  @Test func coloursTurnTheHue() {
    let blue = HSB(Theme.day.body).hue
    let green = HSB(OrbColour.green.apply(Theme.day.body)).hue
    #expect(abs((blue - green) * 360 - 76) < 1)
    #expect(HSB(OrbColour.graphite.apply(Theme.day.body)).saturation < 0.1)
  }

  /// The Return key and the question badge stay readable in every colour, day and night (plan 22's review).
  @Test(arguments: OrbColour.allCases)
  func textOnTheBodyReads(colour: OrbColour) {
    for theme in [Theme.day, Theme.night] {
      let tinted = theme.tinted(colour)
      #expect(tinted.onBody.contrast(with: tinted.body) >= 3)
    }
    // Blue by day keeps its white key.
    #expect(Theme.day.onBody == RGBA(0xFFFFFF))
  }

  /// Graphite's pointer shows on a white page by day.
  @Test func graphiteIsDarkerByDay() {
    let body = Theme.day.tinted(.graphite).body
    #expect(body.contrast(with: RGBA(0xFFFFFF)) >= 3)
    #expect(Theme.night.tinted(.graphite).body.luminance > body.luminance)
  }

  /// Only the pill and the card take clicks; the orb and the space round them don't.
  @Test func onlyTheIslandAndTheCardTakeClicks() throws {
    let model = IslandModel()
    model.quiet = true
    model.caption = Caption(.sosia, "A long answer that is wider than the island.")
    let size = model.groupSize
    let group = CGRect(x: 100, y: 500, width: size.width, height: size.height)
    let rects = model.hitRects(in: group)
    #expect(rects.count == 2)
    let island = rects[0]
    #expect(island.width == model.width && island.height == Tokens.Pill.height)
    #expect(island.minY == group.maxY - model.height)
    #expect(rects[1].maxY == island.minY - Tokens.Island.cardGap && rects[1].minY == group.minY)
    // The orb over the pill lets clicks through.
    #expect(!rects.contains { $0.contains(CGPoint(x: group.midX, y: group.maxY - 10)) })
    // Beside the quiet island, over where the wider card leaves room: not a hit.
    let beside = CGPoint(x: group.minX + 2, y: group.maxY - 2)
    #expect(!rects.contains { $0.contains(beside) })
    model.caption = nil
    #expect(model.hitRects(in: group).count == 1)
  }

  @Test func hsbGoesThereAndBack() {
    for hex: UInt32 in [0x4F86DA, 0x173470, 0xF2F7FF, 0xFF0000, 0x00FF00, 0x808080, 0x000000] {
      let colour = RGBA(hex)
      let back = HSB(colour).rgba(alpha: 1)
      #expect(abs(back.red - colour.red) < 0.001)
      #expect(abs(back.green - colour.green) < 0.001)
      #expect(abs(back.blue - colour.blue) < 0.001)
    }
  }
}
