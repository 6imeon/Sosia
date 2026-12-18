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

/// The transcript box under the island: the island's glass and type, newest line at the bottom, the oldest scrolling
/// off the top once it is full. It never takes a click.
struct TranscriptView: View {
  let model: TranscriptModel

  static let width: CGFloat = 420
  static let maxHeight: CGFloat = 280
  /// Room round the box inside its panel, for the shadow.
  static let margin = NSEdgeInsets(top: 0, left: 30, bottom: 40, right: 30)

  private var theme: Theme { model.theme }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if model.log.lines.isEmpty {
        Text("Nothing said yet.")
          .font(.system(size: 13.5))
          .foregroundStyle(theme.ink3.color)
      }
      ForEach(model.log.lines) { line in text(line) }
    }
    // Its full height, so the frame below can show the newest lines and clip the oldest.
    .fixedSize(horizontal: false, vertical: true)
    .padding(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
    .frame(width: Self.width, alignment: .leading)
    .frame(maxHeight: Self.maxHeight, alignment: .bottom)
    .clipped()
    .background(glass)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .environment(\.colorScheme, theme.isNight ? .dark : .light)
    .accessibilityElement(children: .combine)
    .accessibilityLabel("Transcript")
  }

  private func text(_ line: TranscriptLine) -> some View {
    let runs = IslandMetrics.runs(Caption(line.source, line.text, provisionalWords: line.provisionalWords))
    let ink = line.source == .you ? theme.ink.opacity(0.62) : theme.ink
    var text = AttributedString()
    var who = AttributedString((line.source == .you ? "You" : "Sosia") + "  ")
    who.font = .system(size: 12, weight: .semibold)
    who.foregroundColor = theme.ink3.color
    text += who
    var settled = AttributedString(runs.settled)
    settled.foregroundColor = ink.color
    text += settled
    if !runs.provisional.isEmpty {
      var tail = AttributedString((runs.settled.isEmpty ? "" : " ") + runs.provisional)
      tail.foregroundColor = theme.ink.opacity(0.5).color
      text += tail
    }
    return Text(text)
      .font(.system(size: 13.5))
      .lineSpacing(13.5 * 0.3)
      .frame(maxWidth: .infinity, alignment: .leading)
      .fixedSize(horizontal: false, vertical: true)
  }

  private var glass: some View {
    let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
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
