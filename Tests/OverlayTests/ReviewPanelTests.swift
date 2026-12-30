import AppKit
import SwiftUI
import Testing

@testable import Overlay

/// The frame round what is reviewed, and the finished list (plan 106).
struct ReviewPanelTests {
  private static let screen = CGSize(width: 1_440, height: 900)
  private static let window = CGRect(x: 120, y: 80, width: 940, height: 560)
  private static func layout(_ window: CGRect?, _ box: CGRect?, shape: CGSize = CGSize(width: 940, height: 560))
    -> ReviewLayout
  { ReviewLayout(screen: screen, window: window, shape: shape, box: box) }

  /// The page is where it was, and the note is beside what is lit when there is room.
  @Test func theNoteIsBesideWhatIsLit() throws {
    let place = Self.layout(Self.window, CGRect(x: 0.05, y: 0.4, width: 0.3, height: 0.1))
    let lit = try #require(place.lit)
    #expect(place.picture == Self.window)
    #expect(place.card.x > lit.maxX && place.card.x + ReviewLayout.card < Self.screen.width)
  }

  @Test(arguments: [
    CGRect(x: 0.02, y: 0.5, width: 0.96, height: 0.3), CGRect(x: 0.7, y: 0.9, width: 0.25, height: 0.08),
    CGRect(x: 0, y: 0, width: 0.1, height: 0.1),
  ]) func theNoteAndTheNumbersStayOnTheScreen(_ box: CGRect) {
    for window in [
      Self.window, CGRect(x: 0, y: 0, width: 1_440, height: 900), CGRect(x: -2_000, y: 0, width: 940, height: 560),
    ] {
      let place = Self.layout(window, box, shape: window.size)
      #expect(CGRect(origin: .zero, size: Self.screen).contains(place.picture))
      #expect(place.card.x >= 0 && place.card.x + ReviewLayout.card <= Self.screen.width)
      #expect(place.card.y >= 0 && place.card.y + ReviewLayout.cardHeight <= place.dockY)
      #expect(place.dockY + ReviewLayout.dock <= Self.screen.height)
    }
  }

  /// From the smallest a MacBook can be set to, to one that stands and a very wide one.
  nonisolated static let screens = [
    CGSize(width: 1_024, height: 640), CGSize(width: 1_280, height: 800), CGSize(width: 1_512, height: 982),
    CGSize(width: 1_080, height: 1_920), CGSize(width: 2_294, height: 1_432), CGSize(width: 3_440, height: 1_440),
    CGSize(width: 6_016, height: 3_384),
  ]

  @Test(arguments: screens) func theListFitsEveryScreen(_ screen: CGSize) {
    let whole = CGRect(origin: .zero, size: screen)
    let windows = [
      whole, CGRect(x: 0, y: 121, width: screen.width, height: screen.height - 121),
      CGRect(x: 40, y: 191, width: 500, height: 359), CGRect(x: 30, y: 60, width: 375, height: 200),
      CGRect(x: screen.width - 300, y: 200, width: 900, height: 479),
      CGRect(x: screen.width / 2, y: 121, width: screen.width / 2, height: screen.height - 200),
    ]
    let boxes: [CGRect?] = [
      nil, CGRect(x: 0, y: 0, width: 0.1, height: 0.1), CGRect(x: 0.9, y: 0.9, width: 0.1, height: 0.1),
      CGRect(x: 0.02, y: 0.4, width: 0.96, height: 0.3), CGRect(x: 0.45, y: 0.05, width: 0.1, height: 0.9),
    ]
    for window in windows {
      for box in boxes {
        let place = ReviewLayout(screen: screen, window: window, shape: window.size, box: box)
        let card = CGRect(origin: place.card, size: CGSize(width: ReviewLayout.card, height: ReviewLayout.cardHeight))
        let what = "\(window) \(String(describing: box))"
        #expect(whole.contains(place.picture), "the picture of \(what)")
        #expect(whole.contains(card) && card.maxY <= place.dockY, "the card at \(card) for \(what)")
        #expect(place.dockY + ReviewLayout.dock <= screen.height, "the numbers for \(what)")
      }
    }
  }

  private static let items = [
    ReviewSheet.Item(
      id: 1, title: "Button too close to the text", said: ["This button is too close to the text"],
      called: "Too little white space", couldBe: "More room above the button", place: "localhost:5173",
      box: CGRect(x: 0.06, y: 0.42, width: 0.14, height: 0.08), window: window),
    ReviewSheet.Item(
      id: 2, title: "Headline hard to read", said: ["I can’t really read this", "It’s the pale letters"],
      called: "Low contrast", couldBe: "A darker sky behind it, or darker letters", place: "localhost:5173",
      box: CGRect(x: 0.06, y: 0.18, width: 0.5, height: 0.18), window: window),
    ReviewSheet.Item(
      id: 3, title: "Cards feel cramped",
      said: [
        "These feel cramped, and I don’t know which one I’m meant to pick, because they all look the same to me, and on my "
          + "phone it was even worse, the words went right up to the line and I had to scroll for a long time to get to the last one"
      ], called: "Tight padding", couldBe: "More padding inside, wider gaps between them", place: "localhost:5173",
      box: CGRect(x: 0.06, y: 0.59, width: 0.88, height: 0.3), window: window),
    ReviewSheet.Item(
      id: 4, title: "Too much blue", said: ["Too much blue"], place: "localhost:5173", window: window, isDropped: true),
  ]

  @MainActor private func model(_ items: [ReviewSheet.Item] = items) -> (ReviewModel, () -> [ReviewDeed]) {
    let model = ReviewModel(
      sheet: ReviewSheet(subject: "Tide", items: items), screen: Self.screen, corner: .zero, motion: false)
    final class Done { var deeds: [ReviewDeed] = [] }
    let done = Done()
    model.act = { done.deeds.append($0) }
    return (model, { done.deeds })
  }

  @MainActor @Test func theArrowsGoRoundAndATitleIsKept() {
    let (model, deeds) = model()
    model.step(-1)
    #expect(model.open == 4 && model.seen == [1, 4])
    model.step(1)
    model.draft = "  Button too near  "
    model.step(1)
    #expect(model.open == 2 && deeds() == [.title(1, "Button too near")])
    model.draft = "Headline hard to read"
    model.keepTitle()
    #expect(deeds().count == 1, "nothing was changed")
  }

  @MainActor @Test func joiningTakesTheNextNumber() {
    let (model, deeds) = model()
    model.go(to: 2)
    model.isJoining = true
    model.go(to: 1)
    #expect(deeds() == [.join(2, into: 1)] && model.open == 1 && !model.isJoining)
    // The list as it is then.
    model.take(ReviewSheet(subject: "Tide", items: [Self.items[0], Self.items[2]]))
    #expect(model.item?.id == 1)
  }

  @MainActor @Test func theIslandSaysAReviewIsOn() {
    let island = IslandModel()
    (island.phase, island.reviewLine) = (.working, "Reviewing · 3 noted")
    #expect(island.label == "Reviewing · 3 noted" && !island.pillIsLit)
    island.muted = true
    island.phase = .listening
    #expect(island.label == IslandModel.mutedLabel)
  }

  /// While Sosia puts it right, its steps are said; the list only when it waits (plan 110).
  @MainActor @Test func theIslandSaysTheListIsAside() {
    let island = IslandModel()
    island.asideLine = "Your list · 2 to go"
    (island.phase, island.step) = (.working, "Click “Bold”")
    #expect(island.label == "Click “Bold”")
    island.phase = .listening
    #expect(island.label == "Your list · 2 to go")
    island.phase = .hearing
    #expect(island.label == OverlayPhase.hearing.word)
    (island.phase, island.muted) = (.listening, true)
    #expect(island.label == IslandModel.mutedLabel)
  }

  /// Before and after are the same size, beside each other, with room for the buttons.
  @MainActor @Test func beforeAndAfterFitBesideEachOther() {
    for screen in Self.screens {
      let model = ReviewModel(
        sheet: ReviewSheet(
          subject: "Tide", items: Self.items, compared: .init(id: 2, after: URL(filePath: "/none"), isSame: false)),
        screen: screen, corner: .zero, motion: false)
      let (before, after) = model.pair
      #expect(model.open == 2 && before.size == after.size && before.maxX < after.minX)
      #expect(before.minX >= 0 && after.maxX <= screen.width && after.maxY <= screen.height - 124)
      // The arrows don't leave it.
      model.step(1)
      #expect(model.open == 2)
    }
  }

  /// Writes the list to a folder, to look at: SOSIA_WIDGET_PICTURES=<folder with page.png>.
  @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"] != nil))
  func pictures() throws {
    let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"]))
    let page = folder.appending(path: "page.png")
    let items = Self.items.map { item in
      var item = item
      item.picture = page
      return item
    }
    for (open, isJoining) in [(1, false), (2, true), (3, false), (4, false), (5, false)] {
      var sheet = ReviewSheet(subject: "Tide", items: items, send: "Send 3 to Claude Code")
      if open == 5 { sheet.compared = .init(id: 1, after: page, isSame: false) }
      let model = ReviewModel(sheet: sheet, screen: Self.screen, corner: .zero, motion: false)
      model.go(to: open)
      model.isJoining = isJoining
      let host = NSHostingView(rootView: ReviewView(model: model).background(Color(red: 0.24, green: 0.31, blue: 0.45)))
      host.appearance = NSAppearance(named: .darkAqua)
      host.frame = CGRect(origin: .zero, size: Self.screen)
      host.layoutSubtreeIfNeeded()
      let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: image)
      try #require(image.representation(using: .png, properties: [:])).write(
        to: folder.appending(path: "review-\(open).png"))
    }
  }
}
