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
}

/// The transcript box's state, owned by `Overlay`.
@Observable
final class TranscriptModel {
  var log = TranscriptLog()
  var theme = Theme.day
  var display = DisplayOptions()
}

/// The transcript box under the island (plan 12, design A): the island's glass, as tall as its lines and no taller,
/// up to `maxHeight`. The user's words sit in a tinted bubble on the right, Sosia's on the left after the orb's dot.
/// New lines rise in at the bottom; once it is full the oldest slide off the top under a fade. It never takes a
/// click.
struct TranscriptView: View {
  let model: TranscriptModel

  static let width: CGFloat = 420
  static let maxHeight: CGFloat = 280
  /// Room round the box inside its panel, for the shadow.
  static let margin = NSEdgeInsets(top: 0, left: 30, bottom: 40, right: 30)
  static let padding = EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)
  /// The lines' room: the box's most, less its padding.
  static var listHeight: CGFloat { maxHeight - padding.top - padding.bottom }
  /// The fade over the top of a full box.
  static let fade: CGFloat = 40
  static let fontSize: CGFloat = 13.5
  /// The widest a line may be, as a share of the box: the user's bubble, and Sosia's words.
  static let bubbleShare: CGFloat = 0.74
  static let sosiaShare: CGFloat = 0.86

  /// The lines' own height, measured, so the box fits them; nil until the first measure.
  @State private var contentHeight: CGFloat?

  private var theme: Theme { model.theme }
  private var overflows: Bool { (contentHeight ?? 0) > Self.listHeight }
  private var motion: Animation? { model.display.reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.1) }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if model.log.lines.isEmpty {
        Text("Nothing said yet.")
          .font(.system(size: Self.fontSize))
          .foregroundStyle(theme.ink3.color)
          .padding(.horizontal, 2)
      }
      ForEach(model.log.lines) { line in
        row(line).transition(.opacity.combined(with: .offset(y: 10)))
      }
    }
    .animation(motion, value: model.log.lines.map(\.id))
    // Its full height, measured, so the frame below fits it and clips the oldest lines once it is full.
    .fixedSize(horizontal: false, vertical: true)
    .onGeometryChange(for: CGFloat.self) {
      $0.size.height
    } action: { height in
      // The first measure sets the height at once; later ones grow the box with the line rising in.
      if contentHeight == nil {
        contentHeight = height
      } else {
        withAnimation(motion) { contentHeight = height }
      }
    }
    .frame(width: Self.width - Self.padding.leading - Self.padding.trailing, alignment: .leading)
    .frame(height: min(contentHeight ?? 0, Self.listHeight), alignment: .bottom)
    .clipped()
    .mask { topFade }
    .padding(Self.padding)
    .background(glass)
    // Hidden until measured, so the glass doesn't flash at its padding's height first.
    .opacity(contentHeight == nil ? 0 : 1)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .environment(\.colorScheme, theme.isNight ? .dark : .light)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Transcript")
  }

  @ViewBuilder private func row(_ line: TranscriptLine) -> some View {
    if line.source == .you {
      words(line)
        .padding(EdgeInsets(top: 7, leading: 12, bottom: 7, trailing: 12))
        .background(
          UnevenRoundedRectangle(
            topLeadingRadius: 16, bottomLeadingRadius: 16, bottomTrailingRadius: 5, topTrailingRadius: 16,
            style: .continuous
          )
          .fill(bubble)
        )
        .frame(maxWidth: Self.width * Self.bubbleShare, alignment: .trailing)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("You: \(line.text)")
    } else {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Circle()
          .fill(dot)
          .frame(width: 9, height: 9)
          .shadow(color: dot, radius: 4)
          .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 0.5 }
        words(line)
      }
      .padding(.horizontal, 2)
      .frame(maxWidth: Self.width * Self.sosiaShare, alignment: .leading)
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .combine)
      .accessibilityLabel("Sosia: \(line.text)")
    }
  }

  /// The line's words, the last few fainter while they may still change.
  private func words(_ line: TranscriptLine) -> some View {
    let runs = IslandMetrics.runs(Caption(line.source, line.text, provisionalWords: line.provisionalWords))
    var text = AttributedString(runs.settled)
    text.foregroundColor = theme.ink.color
    if !runs.provisional.isEmpty {
      var tail = AttributedString((runs.settled.isEmpty ? "" : " ") + runs.provisional)
      tail.foregroundColor = theme.ink.opacity(0.5).color
      text += tail
    }
    return Text(text)
      .font(.system(size: Self.fontSize))
      .lineSpacing(Self.fontSize * 0.25)
      .fixedSize(horizontal: false, vertical: true)
  }

  /// The user's bubble: the orb's body, faint.
  private var bubble: Color { theme.body.opacity(theme.isNight ? 0.24 : 0.16).color }
  /// Sosia's dot: the orb's glow at night, its body by day.
  private var dot: Color { (theme.isNight ? theme.glow : theme.body).color }

  /// Opaque, but for a fade over the top once the box is full, so the oldest line slides out under it.
  private var topFade: some View {
    VStack(spacing: 0) {
      LinearGradient(colors: [overflows ? .clear : .black, .black], startPoint: .top, endPoint: .bottom)
        .frame(height: Self.fade)
      Color.black
    }
  }

  private var glass: some View {
    let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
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
    .shadow(color: theme.shadow.color, radius: 20, x: 0, y: 10)
  }
}

/// A view that lets every click through.
final class PassThroughHostingView<Content: View>: NSHostingView<Content> {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
