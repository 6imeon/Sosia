import AppKit
import SwiftUI
import Testing

@testable import Overlay
@testable import WidgetFacts

@MainActor
@Suite struct WidgetDrawingTests {
  /// One of each block, with example facts.
  static let examples: [WidgetCard] = [
    sky(.example(.weather), .cloud), sky(.example(.location), .rain),
    WidgetCard(
      "Pounds to euros", blocks: [.exchange(.init(amount: 250, from: "GBP", to: "EUR", rate: 1.1952))],
      source: "1 GBP is 1.1952 EUR. Daily rate by Frankfurter"),
    WidgetCard(
      "Right now",
      blocks: [
        .cities([
          .init("London", TimeZone(identifier: "Europe/London") ?? .gmt),
          .init("Tokyo", TimeZone(identifier: "Asia/Tokyo") ?? .gmt),
        ])
      ]),
    WidgetLines.read(
      "# Five tallest buildings\n! 828 m | Burj Khalifa, the tallest since 2010 | star\n~ bars | Burj Khalifa 828 | "
        + "Merdeka 118 679 | Shanghai Tower 632 | Makkah Clock Tower 601\n| | Swift | Rust\n| Best for | Apple apps | "
        + "Systems, servers\n| Packages | Swift Package Manager | Cargo\n- Pick Swift for Mac apps\n- 0:00 | Hardest "
        + "topic first\n- 0:25 | Break: stand up, get some water and look out of the window", isWhole: true),
    WidgetCard.offer(.weather), WidgetCard.offer(.trip), .example(.timer), .example(.list), .example(.mac),
    .example(.day), .example(.flight), .example(.fares), WidgetCard.offer(.fares),
    WidgetCard.offer(.flight, hasKey: false), WidgetCard.offer(.day),
    trip(),
    WidgetCard(
      "King’s Cross",
      blocks: [
        .departures([
          departure("63", "Honor Oak", 3, 0xDC241F), departure("Northern", "Morden", 4, 0x000000),
          departure("Circle", "Edgware Road (Circle Line)", 7, 0xFFD300),
          departure("Hammersmith & City", "Barking", 12, 0xF3A9BB), departure("RE1", "Magdeburg Hauptbahnhof", -2, nil),
        ])
      ], source: "Powered by TfL Open Data"),
    WidgetCard("Front Door", blocks: [.camera(.init(.live))]),
    WidgetCard(
      "Front Door", blocks: [.camera(.init(.words("The picture stopped."), shape: 0.75))],
      buttons: [.init("Show again", .camera, isMain: true)]),
    WidgetCard("", blocks: [.agents(agents)]),
  ].compactMap { $0 }

  /// A session that waits, one at work with a long name, and a task of Sosia's own. The logo stands in for a real one.
  static let agents: WidgetCard.Agents = {
    let shape = ProcessInfo.processInfo.environment["SOSIA_AGENT_LOGO"].flatMap {
      FileManager.default.contents(atPath: $0)
    }
    let square =
      "<svg xmlns='http://www.w3.org/2000/svg' width='24' height='24'><path fill='#D97757' d='M4 4h16v16H4z'/></svg>"
    let mark = WidgetCard.AgentMark(
      name: "Agent", logo: shape ?? Data(square.utf8), day: 0xFAE6DC, night: 0x351B12,
      dayBar: 0xB4502C, nightBar: 0xE08360)
    return .init(
      [
        .init(
          id: "a", name: "Invoice export", line: "Asks you, in Visual Studio Code", asks: true, mark: mark, opens: "A"),
        .init(
          id: "b", name: "Move every recipe on the site to the new layout", line: "Busy in Terminal", asks: false,
          mark: mark, opens: "Terminal"),
        .init(id: "c", name: "Tide", line: "Idle", asks: false, mark: mark, opens: nil),
        .init(id: "own 3", name: "Book the train", line: "Sosia, looking at times", asks: false, mark: nil, opens: "S"),
      ], more: 2)
  }()

  /// With a button, as a real one has, under another sky.
  static func sky(_ card: WidgetCard, _ symbol: WidgetCard.Symbol, isDay: Bool = true) -> WidgetCard {
    var card = card
    card.subject = .sky(symbol, isDay: isDay)
    card.buttons = [.init("Open Weather", .open(URL(filePath: "/")))]
    return card
  }

  /// The shortest calendar card.
  static let emptyDay: WidgetCard = {
    var card = WidgetCard.example(.day)
    card.blocks = [.words("Nothing in your calendar.")]
    return card
  }()

  /// One that has rung, with a long name.
  static let rung: WidgetCard = {
    var timer = Countdown("Take the sourdough out of the big oven", 60)
    timer.pause()
    timer.pausedLeft = 0
    return timer.card()
  }()

  /// The other skies, to look at.
  static let skies: [WidgetCard] = [
    (WidgetCard.Symbol.sun, true), (.moon, false), (.partly, true), (.partly, false), (.cloud, false), (.fog, true),
    (.rain, false), (.snow, true), (.snow, false), (.storm, true), (.fog, false),
  ].map { sky(.example(.weather), $0, isDay: $1) }

  private static func departure(_ line: String, _ to: String, _ minutes: Double, _ colour: UInt32?) -> Departure {
    Departure(
      line: line, to: to, platform: "King’s Cross Station, stop D", at: .now.addingTimeInterval(minutes * 60 + 5),
      colour: colour)
  }

  /// A trip with its map: SOSIA_WIDGET_MAP=<png> to see a real one.
  private static func trip() -> WidgetCard {
    let card = WidgetCard.example(.trip)
    guard case .trip(var trip) = card.blocks.first else { return card }
    let picture = ProcessInfo.processInfo.environment["SOSIA_WIDGET_MAP"].flatMap { NSImage(contentsOfFile: $0) }
    if let real = picture?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
      trip.ways[0].map = MapPicture(image: real)
    }
    trip.ways[0].notice = "Circle line: minor delays while we fix a signal at Edgware Road."
    trip.ways[0].buttons = [
      .init("Google Maps", .open(URL(filePath: "/")), isMain: true), .init("Apple Maps", .open(URL(filePath: "/"))),
    ]
    return WidgetCard(card.title, blocks: [.trip(trip)])
  }

  /// Every block takes room, and none is wider than the card.
  @Test func everyBlockDraws() {
    for widget in Self.examples + Self.skies {
      let host = NSHostingView(rootView: WidgetPicture(widget))
      #expect(host.fittingSize.width == Tokens.Widget.width(of: widget))
      #expect((90...700).contains(host.fittingSize.height), "\(widget.title): \(host.fittingSize)")
      for block in widget.blocks {
        let one = NSHostingView(rootView: WidgetPicture(WidgetCard("", blocks: [block])))
        #expect(one.fittingSize.height > 40, "\(block)")
      }
    }
  }

  private static let mark =
    agents.rows.compactMap(\.mark).first
    ?? .init(name: "Agent", logo: Data(), day: 0, night: 0, dayBar: 0, nightBar: 0)

  private static func job(
    _ state: JobLook, _ line: String, steps: Int = 7, answers: [String] = [], latest: AgentFace.Latest? = nil
  ) -> JobCard {
    let now = Date.now
    return JobCard(
      id: 1, title: "Tide", app: "Claude Code", bundleID: nil, state: state, line: line, answers: answers,
      work: AgentFace(
        mark: mark, began: now - 840, ended: state == .done || state == .stopped ? now : nil,
        done: state == .done ? steps : min(4, steps), steps: steps, tokens: steps == 0 ? 0 : 212_400, latest: latest))
  }

  /// A handed-over job's card in each of its states, and one with the most that can be on it (plan 87).
  private static let jobs = [
    job(
      .working, "Drawing the tide curve",
      latest: .init(doing: "Writing TideModel.swift", did: "Wrote TideModel.swift", began: .now - 60, ended: .now - 24)),
    job(
      .working, "Starting", steps: 0,
      latest: .init(
        doing: "Reading a-file-with-a-very-long-name-that-goes-on-and-on.swift", did: "", began: .now - 130)),
    job(.working, "Starting", steps: 0),
    // What it said of its work, and what a command is for (plan 102).
    job(
      .working, "Building the island",
      latest: .init(
        doing: "", did: "Shaping the hills round the bay so that the river reaches the sea by the village,",
        began: .now - 150, ended: .now - 150)),
    job(
      .working, "Building the island",
      latest: .init(doing: "Run the terrain tests", did: "Done: Run the terrain tests,", began: .now - 42)),
    job(
      .needsYou, "Which places should it have at first?", answers: ["Only the nearest", "Let me pick a few"],
      latest: .init(doing: "Running a command", did: "Ran a command", began: .now)),
    job(.done, "Claude Code says: Tide shows today’s tides for three places. Open Tide.app in its folder."),
    job(.stopped, "Stopped"),
    job(
      .needsYou, "Let it run this? " + String(repeating: "xcodebuild -scheme Tide ", count: 7),
      answers: ["Allow", "Don’t allow"]),
  ]

  /// Stop works while the agent is busy. Only other buttons, or the same elsewhere, make a click wait.
  @Test func whatItDoesLeavesItsButtonsWorking() {
    let does = { (words: String) in AgentFace.Latest(doing: words, did: words, began: .now) }
    let before = Self.job(.working, "Drawing", latest: does("Writing a.swift"))
    #expect(!JobCardMetrics.changesAClick(before, Self.job(.working, "Drawing", latest: does("Running a command"))))
    #expect(!JobCardMetrics.changesAClick(before, Self.job(.working, "Testing", latest: does("Running a command"))))
    #expect(JobCardMetrics.changesAClick(before, Self.job(.working, "Drawing")))
    #expect(JobCardMetrics.changesAClick(before, Self.job(.done, "Drawing")))
    let asks = { (line: String) in Self.job(.needsYou, line, answers: ["Allow", "Don’t allow"]) }
    #expect(
      JobCardMetrics.changesAClick(asks("Run a?"), asks("Run b?"))
        && !JobCardMetrics.changesAClick(asks("Run a?"), asks("Run a?")))
  }

  /// The island makes room for a card before it draws it, so the two must agree.
  @Test func aJobsCardIsAsTallAsTheIslandThinks() throws {
    for job in Self.jobs {
      let view = Self.work(job, try #require(job.work), theme: .day)
      let size = NSHostingView(rootView: view).fittingSize
      #expect(abs(size.height - JobCardMetrics.size(job).height) <= 1, "\(job.line)")
    }
  }

  private static func work(_ job: JobCard, _ face: AgentFace, theme: Theme) -> WorkCardView {
    WorkCardView(job: job, face: face, theme: theme, isContrasty: false, caretX: 60, close: {}, action: { _ in })
  }

  static let ideas: [WidgetCard.Idea] = [
    .init(id: "a", words: "What am I looking at?"), .init(id: "b", words: "Open Notes and start a list."),
    .init(id: "c", words: "Make me an app that…"),
    .init(id: "d", words: "Will it rain tomorrow?", needs: "Turn on Weather"),
    .init(id: "e", words: "What’s on tomorrow?", needs: "Turn on your calendar"),
  ]

  /// The rows are on the ring, evenly, and inside the card, however many there are.
  @Test func theThingsToSayAreRoundTheOrb() {
    for count in 1...5 {
      let dots = (0..<count).map { Tokens.Ideas.dot($0, of: count) }
      for dot in dots {
        #expect(
          abs(hypot(dot.x - Tokens.Ideas.centre, dot.y - Tokens.Ideas.height(count) / 2) - Tokens.Ideas.ring) < 0.01)
        #expect(dot.x > 0 && dot.y > 30 && dot.y < Tokens.Ideas.height(count) - 30)
      }
    }
  }

  /// White and amber read on the sky, whatever colour the orb is.
  @Test func theThingsToSayReadInEveryColour() {
    for colour in OrbColour.allCases {
      let sky = Tokens.Ideas.sky(Theme.day.tinted(colour))
      #expect(Tokens.Ideas.ink.contrast(with: sky) >= 7 && Tokens.Ideas.off.contrast(with: sky) >= 4.5)
    }
  }

  private static var faces: [AnyView] {
    [false, true].flatMap { isNight in
      let asks = WidgetModel(
        WidgetCard(
          "",
          blocks: [
            .asks(
              .init(
                name: "invoices", line: "Which currency should the totals be in?",
                face: AgentFace(mark: mark, place: "Terminal")))
          ], buttons: [.init("Open", .agent("a"), isMain: true)]))
      asks.isNight = isNight
      let theme: Theme = isNight ? .night : .day
      let setup = WidgetModel(
        WidgetCard(
          "",
          blocks: [
            .asks(
              .init(
                name: "Not installed",
                line:
                  "This is its terminal program. The Grok Build app doesn’t bring it. Its maker’s own installer puts it on "
                  + "this Mac, then you sign in:\ncurl -fsSL https://x.ai/cli/unified/install.sh | bash",
                face: AgentFace(mark: mark)))
          ],
          buttons: [.init("Install in Terminal", .agent("a"), isMain: true), .init("Not now", .agent("b"))]))
      setup.isNight = isNight
      return [asks, setup].map { AnyView(WidgetView(model: $0, close: {}).frame(width: Tokens.Widget.agentsWidth)) }
        + jobs.compactMap { job in
          job.work.map { AnyView(work(job, $0, theme: theme)) }
        }
    }
  }

  /// Writes them to a folder, to look at: SOSIA_WIDGET_PICTURES=<folder>.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"] != nil))
  func pictures() throws {
    let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"]))
    let plain = (Self.examples + Self.skies).map { AnyView(WidgetPicture($0)) }
    // As on the screen, with their ×, and then with more contrast.
    let real = [false, true].flatMap { isContrasty in
      [Self.trip(), Self.emptyDay, Self.rung, .example(.list), .example(.timer), .example(.weather)].map { card in
        let model = WidgetModel(card)
        model.increaseContrast = isContrasty
        return AnyView(WidgetView(model: model, close: {}).frame(width: Tokens.Widget.width))
      }
    }
    let agents = [(false, nil), (true, nil), (true, "b")].map { isNight, pointed in
      let model = WidgetModel(WidgetCard("", blocks: [.agents(Self.agents)]))
      (model.isNight, model.pointed) = (isNight, pointed)
      return AnyView(WidgetView(model: model, close: {}).frame(width: Tokens.Widget.agentsWidth))
    }
    let renderer = OverlayRenderer(try OverlayRenderer.compile())
    let ideas = [OrbColour.blue, .coral].flatMap { colour in
      [5, 3].map { count in
        let model = WidgetModel(WidgetCard("", blocks: [.ideas(Array(Self.ideas.prefix(count)))]))
        model.theme = Theme.day.tinted(colour)
        model.pointed = count == 3 ? "b" : nil
        let palette = model.theme.orbPalette
        model.orb = OrbStill.render(renderer, pixels: 660, palette: palette)
          .map { NSImage(cgImage: $0, size: NSSize(width: 330, height: 330)) }
        return AnyView(WidgetView(model: model, close: {}).frame(width: Tokens.Ideas.width))
      }
    }
    for (index, view) in (ideas + agents + Self.faces + plain + real).enumerated() {
      let host = NSHostingView(rootView: view.padding(16).background(Color(white: 0.45)))
      host.frame = CGRect(origin: .zero, size: host.fittingSize)
      host.layoutSubtreeIfNeeded()
      let picture = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: picture)
      try picture.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "w\(index).png"))
    }
  }
}
