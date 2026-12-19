import CoreGraphics
import Testing

@testable import Overlay

/// The quiet island, its card and the orb's colour (plan 22).
@Suite struct QuietIslandTests {
  @Test func theQuietIslandIsTheOrbAndTwoButtons() {
    // Padding 11, the orb's 40, a gap of 6, Mute 32, 4, Stop 32.
    #expect(IslandMetrics.quietWidth == 125)
    let model = IslandModel()
    model.quiet = true
    #expect(model.width == 125)
    #expect(model.height == IslandMetrics.height(caption: false, asking: false))
  }

  @Test func quietWordsGoInACardUnderTheIsland() throws {
    let model = IslandModel()
    model.quiet = true
    model.caption = Caption(.sosia, "It's 9:14 pm in Tokyo.")
    #expect(model.card != nil)
    #expect(!model.wide)
    #expect(model.width == 125)
    let card = try #require(model.cardSize)
    let size = model.groupSize
    #expect(size.height == model.height + Tokens.Island.cardGap + card.height)
    #expect(size.width == max(125, card.width))
    // Spoken, the same words are the island's caption row: no card.
    model.quiet = false
    #expect(model.card == nil)
    #expect(model.wide)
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

  /// Only the island and the card take clicks; the space round them doesn't.
  @Test func onlyTheIslandAndTheCardTakeClicks() throws {
    let model = IslandModel()
    model.quiet = true
    model.caption = Caption(.sosia, "A long answer that is wider than the island.")
    let size = model.groupSize
    let group = CGRect(x: 100, y: 500, width: size.width, height: size.height)
    let rects = model.hitRects(in: group)
    #expect(rects.count == 2)
    let island = rects[0]
    #expect(island.width == IslandMetrics.quietWidth && island.maxY == group.maxY)
    #expect(rects[1].maxY == island.minY - Tokens.Island.cardGap && rects[1].minY == group.minY)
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
