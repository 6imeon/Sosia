import AppKit
import SwiftUI

/// One line of the transcript: the user's words or Sosia's, updated in place by its id as they come
/// (docs/research/draw-write-transcript.md §6). Holds what was said: never log it.
nonisolated public struct TranscriptLine: Sendable, Equatable, Identifiable {
  public let id: Int
  public var source: Caption.Source
  public var text: String
  /// The last few words may still change (the user is mid-sentence): shown fainter.
  public var provisionalWords: Int

  public init(id: Int, source: Caption.Source, text: String, provisionalWords: Int = 0) {
    self.id = id
    self.source = source
    self.text = text
    self.provisionalWords = provisionalWords
  }
}

/// The lines so far, newest last, kept in memory only and never written anywhere.
nonisolated struct TranscriptLog: Equatable {
  /// The most it keeps; older lines go first.
  static let limit = 200

  private(set) var lines: [TranscriptLine] = []

  /// Adds the line, or replaces the one with its id. An empty line is dropped instead.
  mutating func put(_ line: TranscriptLine) {
    guard !line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      drop(line.id)
      return
    }
    if let index = lines.firstIndex(where: { $0.id == line.id }) {
      lines[index] = line
      return
    }
    lines.append(line)
    if lines.count > Self.limit { lines.removeFirst(lines.count - Self.limit) }
  }

  mutating func drop(_ id: Int) {
    lines.removeAll { $0.id == id }
  }

  /// The lines the captions show: the newest two, so a question and its answer stay together.
  static let captionCount = 2
  var captions: [TranscriptLine] { Array(lines.suffix(Self.captionCount)) }
}

/// The transcript box's state, owned by `Overlay`.
@Observable
final class TranscriptModel {
  var log = TranscriptLog()
  var theme = Theme.day
  var display = DisplayOptions()
  /// How many times the box has come on screen. Each time, faded captions show again for a spell.
  var reveals = 0
  /// Someone is talking or Sosia is at work: the captions stay up however long it takes.
  var busy = false
  /// The task's checklist, shown above the captions while there is one (plan 17).
  var plan: TaskList?
}

/// How one speaker's caption looks.
nonisolated struct CaptionStyle: Equatable {
  let size: CGFloat
  let weight: Font.Weight
  /// The most lines it takes. Longer words are cut in the middle, so the first and the newest always show.
  let lineLimit: Int
  let maxWidth: CGFloat
  let radius: CGFloat
  let padding: EdgeInsets
  /// Between the marker and the words.
  let spacing: CGFloat
  /// The extra space between lines of a caption, as a share of its type size.
  static let lineSpacing: CGFloat = 0.2

  /// The user: smaller and fainter, after a ring.
  static let you = CaptionStyle(
    size: 13.5, weight: .regular, lineLimit: 2, maxWidth: 520, radius: 14,
    padding: EdgeInsets(top: 6, leading: 13, bottom: 6, trailing: 13), spacing: 8)
  /// Sosia: larger, after the orb's dot.
  static let sosia = CaptionStyle(
    size: 16, weight: .medium, lineLimit: 3, maxWidth: 560, radius: 16,
    padding: EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16), spacing: 9)

  static func of(_ source: Caption.Source) -> CaptionStyle { source == .you ? .you : .sosia }

  /// The height of a pill at its line limit, with the text's line spacing.
  var tallest: CGFloat {
    let line = (size * 1.2).rounded(.up) + size * Self.lineSpacing
    return line * CGFloat(lineLimit) + padding.top + padding.bottom
  }
}

/// The transcript under the island as captions (plan 13, design B): no box, just the newest two lines, each on
/// its own small pill of the island's glass. Sosia's words are larger, after the orb's dot; the user's are
/// smaller and fainter, after a ring. A new line rises in, the older one dims and the one before shrinks away.
/// Once nobody has spoken for a spell they fade, until someone speaks again. It never takes a click.
struct TranscriptView: View {
  let model: TranscriptModel

  /// The panel's room for the captions: the widest pill, and the two tallest with the gap between them.
  static let width: CGFloat = CaptionStyle.sosia.maxWidth + 40
  static let spacing: CGFloat = 6
  static let captionsHeight: CGFloat = (CaptionStyle.sosia.tallest + spacing + CaptionStyle.you.tallest).rounded(.up)
  /// The list pill's padding round its rows.
  static let planPadding = EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 16)

  /// The panel's room: the captions, and the plan above them when there is one.
  static func height(plan: TaskList?) -> CGFloat {
    guard let plan else { return captionsHeight }
    let pill = TaskListView.height(items: plan.items.count) + planPadding.top + planPadding.bottom
    return (pill + spacing + captionsHeight).rounded(.up)
  }
  /// Room round the captions inside their panel, for the shadow.
  static let margin = NSEdgeInsets(top: 0, left: 30, bottom: 40, right: 30)
  /// After this long with nothing new and nobody busy, the captions fade away.
  static let quietAfter: Duration = .seconds(6)

  // `@State` spelt out: in the macOS 27 SDK it is a macro whose plugin ships only with Xcode, and Sosia must
  // build with the Command Line Tools alone.
  private var _quiet = State(initialValue: false)
  /// Nothing new for `quietAfter`: the captions are faded out.
  private var quiet: Bool {
    get { _quiet.wrappedValue }
    nonmutating set { _quiet.wrappedValue = newValue }
  }

  /// What restarts the quiet clock: a new or changed line, the box coming back on screen, or a change in who is
  /// busy.
  private struct Activity: Equatable {
    let log: TranscriptLog
    let reveals: Int
    let busy: Bool
    let plan: TaskList?
  }

  private var theme: Theme { model.theme }
  private var reduceMotion: Bool { model.display.reduceMotion }
  /// With Reduce Motion, lines only fade: no spring, no rise, no shrink.
  private var motion: Animation {
    reduceMotion ? .easeInOut(duration: 0.25) : .spring(duration: 0.4, bounce: 0.1)
  }
  private var lineTransition: AnyTransition {
    reduceMotion
      ? .opacity
      : .asymmetric(
        insertion: .opacity.combined(with: .offset(y: 10)),
        removal: .opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
  }

  var body: some View {
    let captions = model.log.captions
    VStack(spacing: Self.spacing) {
      if let plan = model.plan {
        TaskListView(list: plan, theme: theme)
          .padding(Self.planPadding)
          .background(glass(radius: 14))
          .frame(maxWidth: CaptionStyle.sosia.maxWidth)
          .transition(.opacity)
      }
      if captions.isEmpty {
        pill(.you) {
          Text("Nothing said yet.")
            .font(.system(size: CaptionStyle.you.size))
            .foregroundStyle(theme.ink3.color)
        }
      }
      ForEach(captions) { line in
        caption(line)
          .opacity(line.id == captions.last?.id ? 1 : 0.6)
          .transition(lineTransition)
      }
    }
    .animation(motion, value: captions.map(\.id))
    .animation(motion, value: model.plan)
    .frame(width: Self.width)
    .opacity(quiet ? 0 : 1)
    .animation(.easeInOut(duration: 0.5), value: quiet)
    .task(id: Activity(log: model.log, reveals: model.reveals, busy: model.busy, plan: model.plan)) {
      quiet = false
      guard !model.busy else { return }
      try? await Task.sleep(for: Self.quietAfter)
      if !Task.isCancelled { quiet = true }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .environment(\.colorScheme, theme.isNight ? .dark : .light)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Transcript")
  }

  private func caption(_ line: TranscriptLine) -> some View {
    let style = CaptionStyle.of(line.source)
    let you = line.source == .you
    return pill(style) {
      HStack(alignment: .firstTextBaseline, spacing: style.spacing) {
        marker(you: you)
        words(line, style: style, ink: you ? theme.ink2 : theme.ink)
      }
    }
    .frame(maxWidth: style.maxWidth)
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(you ? "You" : "Sosia"): \(line.text)")
  }

  /// A hollow ring for the user; the orb's dot, glowing, for Sosia.
  @ViewBuilder private func marker(you: Bool) -> some View {
    if you {
      Circle()
        .strokeBorder(theme.ink3.color, lineWidth: 1.5)
        .frame(width: 8, height: 8)
        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 0.5 }
    } else {
      Circle()
        .fill(dot)
        .frame(width: 9, height: 9)
        .shadow(color: dot, radius: 4)
        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
    }
  }

  /// The line's words, the last few fainter while they may still change. Past its line limit the middle goes, so
  /// the newest words always show.
  private func words(_ line: TranscriptLine, style: CaptionStyle, ink: RGBA) -> some View {
    let runs = IslandMetrics.runs(Caption(line.source, line.text, provisionalWords: line.provisionalWords))
    var text = AttributedString(runs.settled)
    text.foregroundColor = ink.color
    if !runs.provisional.isEmpty {
      var tail = AttributedString((runs.settled.isEmpty ? "" : " ") + runs.provisional)
      tail.foregroundColor = ink.opacity(0.55).color
      text += tail
    }
    return Text(text)
      .font(.system(size: style.size, weight: style.weight))
      .lineSpacing(style.size * CaptionStyle.lineSpacing)
      .lineLimit(style.lineLimit)
      .truncationMode(.head)
      .multilineTextAlignment(.leading)
      .fixedSize(horizontal: false, vertical: true)
  }

  /// Sosia's dot: the orb's glow at night, its body by day.
  private var dot: Color { (theme.isNight ? theme.glow : theme.body).color }

  /// A small pill of the island's glass round `content`.
  private func pill(_ style: CaptionStyle, @ViewBuilder _ content: () -> some View) -> some View {
    content()
      .padding(style.padding)
      .background(glass(radius: style.radius))
  }

  private func glass(radius: CGFloat) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    let solid = model.display.reduceTransparency || model.display.increaseContrast
    return ZStack {
      if !solid { GlassEffect().clipShape(shape) }
      shape.fill(solid ? theme.window.color : theme.glass.color)
      if model.display.increaseContrast {
        shape.strokeBorder(theme.ink.opacity(0.3).color, lineWidth: 1)
      } else {
        shape.strokeBorder(theme.glassLine.color, lineWidth: 0.5)
      }
    }
    .compositingGroup()
    .shadow(color: theme.shadow.color, radius: 14, x: 0, y: 6)
  }
}

/// A view that lets every click through.
final class PassThroughHostingView<Content: View>: NSHostingView<Content> {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
