import AppKit
import WidgetFacts

/// How a task looks beside the island (plan 29, docs/design/task-icons.html design 1).
nonisolated public enum JobLook: String, Sendable, Equatable, CaseIterable {
  case queued, working, waiting, needsYou, done, stopped, failed

  /// The card's chip.
  public var words: String {
    switch self {
    case .queued: "Waiting its turn"
    case .working: "Working"
    case .waiting: "Waiting on app"
    case .needsYou: "Needs you"
    case .done: "Done"
    case .stopped: "Stopped"
    case .failed: "Failed"
    }
  }
}

/// One task as the overlay shows it: an icon beside the island, and its card. Holds the owner's and the model's
/// words: never log them.
nonisolated public struct JobCard: Sendable, Equatable, Identifiable {
  public var id: Int
  public var title: String
  public var app: String
  public var bundleID: String?
  public var state: JobLook
  /// The latest step, or the question while it needs the owner.
  public var line: String
  /// The answers the card offers while it needs the owner.
  public var answers: [String]
  /// Set for a job handed over to a coding agent: it has a card of its own (plan 87).
  public var work: AgentFace?

  public init(
    id: Int, title: String, app: String, bundleID: String?, state: JobLook, line: String, answers: [String] = [],
    work: AgentFace? = nil
  ) {
    self.id = id
    self.title = title
    self.app = app
    self.bundleID = bundleID
    self.state = state
    self.line = line
    self.answers = answers
    self.work = work
  }

  /// Whether a handed-over job's card shows all of this line. One row is kept back, as text is drawn a hair wider than it is
  /// measured.
  nonisolated public static func showsWhole(_ line: String) -> Bool {
    AgentFaceMetrics.rows(line) < AgentFaceMetrics.mostLines
  }
}

/// A button on a task's card. Only the owner's own click sends one.
nonisolated public enum JobAction: Sendable, Equatable {
  /// Brings the task's app to the front.
  case show
  /// Ends this task.
  case stop
  /// Takes it off the board.
  case clear
  /// One of the answers the card offered.
  case answer(String)
  /// An answer on a handed-over job's card, with the question it stood under: by the time of the click, another may have
  /// come up.
  case reply(String, to: String)
  /// Opens what a handed-over job made, and looks at it.
  case tryIt
  /// Shows its folder.
  case folder
  /// Opens its conversation in the agent's own program.
  case openAgent
  /// Goes on with one that stopped.
  case carryOn

  var isAnswer: Bool {
    switch self {
    case .answer, .reply: true
    default: false
    }
  }
}

/// Where the task icons and the open card go, from the top centre of the island's group, y down (plan 29). Pure
/// but for font metrics, so it is tested without a screen.
struct JobLayout: Equatable {
  struct Spot: Equatable {
    var id: Int
    /// The icon's centre.
    var centre: CGPoint
  }

  /// The icon's size, without its ring.
  var size: CGFloat
  var spots: [Spot]
  /// The open card's frame, when one is open.
  var card: CGRect?

  /// The icon with its ring round it.
  var outer: CGFloat { Tokens.Job.outer(size) }

  /// How far inside the screen's edges the card stays.
  static let screenMargin: CGFloat = 8

  /// The most icons shown, six a side: as many as fit beside the widest island on a 1,024 pt screen. Only research
  /// that waits its turn can go past it (plan 55); it gets its icon as others leave.
  static let most = 12

  /// `island` is the island's (or the pill's) width and `row` the height of its row's middle. Tasks that need the
  /// owner go nearest the island, then the rest in the order they started, alternating left and right, and what waits
  /// its turn last. The card
  /// hangs under its icon, below anything of the island's it would cover (`clear`: the island and its card), and
  /// is moved in to stay `screenMargin` inside the screen (`screenHalf`: half the screen's width).
  static func make(
    jobs: [JobCard], open: Int?, small: Bool, island width: CGFloat, row: CGFloat, clear: CGSize,
    screenHalf: CGFloat = .infinity
  ) -> JobLayout {
    let size = small ? Tokens.Job.smallIcon : Tokens.Job.icon
    let outer = Tokens.Job.outer(size)
    let order = jobs.enumerated().sorted { a, b in
      let (rankA, rankB) = (rank(a.element.state), rank(b.element.state))
      return rankA != rankB ? rankA < rankB : a.offset < b.offset
    }.prefix(most)
    var spots: [Spot] = []
    for (index, job) in order.map(\.element).enumerated() {
      let side: CGFloat = index.isMultiple(of: 2) ? -1 : 1
      let place = CGFloat(index / 2)
      let x = side * (width / 2 + Tokens.Job.gap + outer / 2 + place * (outer + Tokens.Job.gap))
      spots.append(Spot(id: job.id, centre: CGPoint(x: x, y: row)))
    }
    var card: CGRect?
    if let open, let spot = spots.first(where: { $0.id == open }), let job = jobs.first(where: { $0.id == open }) {
      let cardSize = JobCardMetrics.size(job)
      var top = spot.centre.y + outer / 2 + Tokens.Job.cardGap
      // Under the island and its card when it would cover them.
      if abs(spot.centre.x) - cardSize.width / 2 < clear.width / 2 {
        top = max(top, clear.height + Tokens.Job.cardGap)
      }
      var x = spot.centre.x - cardSize.width / 2
      let limit = screenHalf - screenMargin
      if x + cardSize.width > limit { x = limit - cardSize.width }
      if x < -limit { x = -limit }
      card = CGRect(x: x, y: top, width: cardSize.width, height: cardSize.height)
    }
    return JobLayout(size: size, spots: spots, card: card)
  }

  private static func rank(_ look: JobLook) -> Int {
    switch look {
    case .needsYou: 0
    case .queued: 2
    default: 1
    }
  }

  /// With speech off, the task whose card opens by itself: one that has just come to need the owner, or asks a new
  /// question, unless the open card itself is waiting on the owner. With `ended` (Sosia dozing, plan 37), also one
  /// that has just finished or failed.
  static func opensByItself(before: [JobCard], after: [JobCard], open: Int?, ended: Bool = false) -> Int? {
    if let open, after.first(where: { $0.id == open })?.state == .needsYou { return nil }
    return after.first { job in
      let tells = job.state == .needsYou || (ended && (job.state == .done || job.state == .failed))
      guard tells, job.id != open else { return false }
      guard let old = before.first(where: { $0.id == job.id }) else { return true }
      return old.state != job.state || old.line != job.line
    }?.id
  }

  /// How far the icons and card reach from the middle, and down from the top.
  var reach: CGSize {
    var half: CGFloat = 0
    var down: CGFloat = 0
    for spot in spots {
      half = max(half, abs(spot.centre.x) + outer / 2)
      down = max(down, spot.centre.y + outer / 2)
    }
    if let card {
      half = max(half, abs(card.minX), abs(card.maxX))
      down = max(down, card.maxY)
    }
    return CGSize(width: half, height: down)
  }
}

/// The task card's size: its title row, its line wrapped at most three lines, the app, and its buttons wrapped
/// into rows (plan 29).
enum JobCardMetrics {
  static let titleFont = NSFont.systemFont(ofSize: 13.5, weight: .bold)
  static let lineFont = NSFont.systemFont(ofSize: 13, weight: .regular)
  static let appFont = NSFont.systemFont(ofSize: 11.5, weight: .regular)
  static let buttonFont = NSFont.systemFont(ofSize: 12, weight: .semibold)

  static var textWidth: CGFloat { Tokens.Job.cardWidth - 2 * Tokens.Job.cardPadding.width }

  /// The buttons the card shows for its state, in order.
  static func buttons(_ job: JobCard) -> [(title: String, action: JobAction)] {
    if let work = job.work { return workButtons(job, work) }
    return switch job.state {
    case .queued, .working, .waiting: [("Show", .show), ("Stop this task", .stop)]
    case .needsYou: job.answers.map { ($0, JobAction.answer($0)) } + [("Show me", .show), ("Stop this task", .stop)]
    case .done, .stopped, .failed: [("Show", .show), ("Clear", .clear)]
    }
  }

  private static func workButtons(_ job: JobCard, _ work: AgentFace) -> [(title: String, action: JobAction)] {
    switch job.state {
    case .queued, .working, .waiting: [("Stop", .stop)]
    case .needsYou: job.answers.map { ($0, JobAction.reply($0, to: job.line)) } + [("Stop", .stop)]
    case .done:
      [
        ("Try it for me", .tryIt), ("Show folder", .folder), ("Open in \(work.mark.name)", .openAgent),
        ("Clear", .clear),
      ]
    case .stopped, .failed: [("Carry on", .carryOn), ("Show folder", .folder), ("Clear", .clear)]
    }
  }

  static func buttonWidth(_ title: String) -> CGFloat {
    IslandMetrics.textWidth(title, buttonFont) + 2 * Tokens.Job.buttonPadding
  }

  /// The buttons' rows, wrapped at the card's text width as the card draws them.
  static func buttonRows(_ job: JobCard) -> Int {
    let widths = buttons(job).map { buttonWidth($0.title) }
    return max(ButtonWrap.rows(widths, in: textWidth, gap: Tokens.Job.buttonGap).count, 1)
  }

  static func lineHeight(_ font: NSFont) -> CGFloat { (font.ascender - font.descender + font.leading).rounded(.up) }

  /// The line's height, wrapped at the text width, at most three lines.
  static func lineTextHeight(_ text: String) -> CGFloat {
    let bounds = (text as NSString).boundingRect(
      with: CGSize(width: textWidth, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin],
      attributes: [.font: lineFont])
    let line = lineHeight(lineFont)
    return min(max(bounds.height.rounded(.up), line), 3 * line)
  }

  /// Whether a click aimed at a card as it was could now press another button, or answer another question.
  static func changesAClick(_ before: JobCard?, _ after: JobCard?) -> Bool {
    guard let before, let after else { return true }
    return before.state != after.state || buttons(before).map(\.action) != buttons(after).map(\.action)
      || size(before) != size(after) || (after.state == .needsYou && before.line != after.line)
  }

  static func size(_ job: JobCard) -> CGSize {
    if let work = job.work {
      return AgentFaceMetrics.size(
        work, line: job.line, asks: job.state == .needsYou, buttons: buttons(job).map(\.title))
    }
    let rows = CGFloat(buttonRows(job))
    let buttons = rows * Tokens.Job.buttonHeight + (rows - 1) * Tokens.Job.buttonGap
    let height =
      2 * Tokens.Job.cardPadding.height + Tokens.Job.titleHeight + Tokens.Job.cardSpacing
      + lineTextHeight(job.line) + Tokens.Job.cardSpacing + lineHeight(appFont) + Tokens.Job.cardSpacing + 4
      + buttons
    return CGSize(width: Tokens.Job.cardWidth, height: height.rounded(.up))
  }
}

/// Wraps buttons into rows: each row takes buttons while they fit, a button wider than the row gets a row of its
/// own, cut to the row's width. The card's measured height and its drawn buttons both use this, so they can't
/// drift apart.
nonisolated enum ButtonWrap {
  /// The buttons' indices, row by row.
  static func rows(_ widths: [CGFloat], in width: CGFloat, gap: CGFloat) -> [[Int]] {
    var rows: [[Int]] = []
    var row: [Int] = []
    var used: CGFloat = 0
    for (index, natural) in widths.enumerated() {
      let size = min(natural, width)
      if !row.isEmpty, used + gap + size > width {
        rows.append(row)
        row = []
        used = 0
      }
      used += (row.isEmpty ? 0 : gap) + size
      row.append(index)
    }
    if !row.isEmpty { rows.append(row) }
    return rows
  }
}
