import AppKit
import Safety
import SwiftUI

/// A question taken apart, so each part can look like what it is. Nothing in it is left out.
extension ConfirmCard {
  struct Parts: Equatable {
    /// What to know before reading on: where the words came from, or what changed meanwhile.
    var before: [String] = []
    var question = ""
    /// What the question says about itself, after its question mark.
    var note = ""
    /// The lines under it: a message, a script, a list.
    var lines = ""
  }

  var parts: Parts {
    var parts = Parts()
    var lines = summary.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    // A chat that moved on says so first.
    let isAsking = { (line: String) in line.hasSuffix("?") || line.hasSuffix(":") }
    let place = isAsking(lines[0]) || lines[0].contains("? ") ? 0 : lines.firstIndex(where: isAsking) ?? 0
    parts.before = Array(lines[..<place])
    parts.question = lines[place]
    lines.removeFirst(place + 1)
    parts.lines = lines.joined(separator: "\n")
    for lead in ["Turn on the notebook. ", "Turn on standing orders. ", "Turn on routines. ", Self.fromScreen]
    where parts.question.hasPrefix(lead) {
      parts.before.append(String(lead.dropLast()))
      parts.question.removeFirst(lead.count)
    }
    // Not one inside a quotation.
    let isOutside = { (end: Range<String.Index>) in
      let before = parts.question[..<end.lowerBound]
      return before.count { $0 == "“" } == before.count { $0 == "”" }
    }
    if let end = parts.question.ranges(of: "? ").first(where: isOutside) {
      parts.note = String(parts.question[end.upperBound...])
      parts.question = String(parts.question[..<end.lowerBound]) + "?"
    }
    return parts
  }

  static let fromScreen = "From the screen, not from you. "

  /// Short enough for one line beside its keys.
  var isLine: Bool {
    facts.isEmpty && !summary.contains("\n") && !summary.hasPrefix(Self.fromScreen)
      && IslandMetrics.textWidth(summary, ConfirmPanel.questionFont) <= ConfirmPanel.questionWidth
  }

  /// All of it, for VoiceOver.
  var spoken: String { ([summary] + facts.map { "\($0.label): \($0.text)" }).joined(separator: "\n") }
}

/// The question with room to read: what is asked, what it is about in a box of its own, and the keys under it.
struct ConfirmSheet: View {
  let card: ConfirmCard
  let theme: Theme
  let answer: (Bool) -> Void
  private static let width: CGFloat = 380

  var body: some View {
    let parts = card.parts
    let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
    VStack(alignment: .leading, spacing: 10) {
      ForEach(Array(parts.before.enumerated()), id: \.offset) { _, line in
        HStack(alignment: .firstTextBaseline, spacing: 6) {
          Image(systemName: "exclamationmark.circle.fill").font(.system(size: 11, weight: .semibold))
          words(line, size: 12, weight: .medium, ink: theme.job(.needsYou))
        }
        .foregroundStyle(theme.job(.needsYou).color)
      }
      words(parts.question, size: 14, weight: .semibold, ink: theme.ink)
      if !parts.lines.isEmpty || !card.facts.isEmpty {
        VStack(alignment: .leading, spacing: 8) {
          ForEach(Array(card.facts.enumerated()), id: \.offset) { _, fact in row(fact) }
          if !parts.lines.isEmpty { words(parts.lines, size: 13, weight: .regular, ink: theme.ink) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.ink.opacity(0.07).color))
      }
      if !parts.note.isEmpty { words(parts.note, size: 12, weight: .regular, ink: theme.ink2) }
      HStack(spacing: 8) {
        Spacer(minLength: 0)
        KeyCap(key: .returnKey, title: card.button, theme: theme, isByClick: card.isByClick) { answer(true) }
        KeyCap(key: .escape, title: card.cancel, theme: theme, isByClick: card.isByClick) { answer(false) }
      }
      .padding(.top, 2)
    }
    .padding(14)
    .frame(width: Self.width)
    .background(
      shape.fill(theme.window.opacity(0.97).color)
        .overlay(shape.strokeBorder(theme.glassLine.color, lineWidth: 0.5))
    )
    .environment(\.colorScheme, theme.isNight ? .dark : .light)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Waiting for you: \(card.spoken)")
  }

  /// A short one beside its label, a long one under it.
  @ViewBuilder private func row(_ fact: AskedFact) -> some View {
    if fact.text.isEmpty {
      if fact.look == .term {
        words(fact.label, size: 15, weight: .bold, ink: theme.ink)
      } else {
        words(fact.label, size: 12, weight: .semibold, ink: theme.ink2)
      }
    } else if fact.isShort {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        label(fact.label).frame(width: 88, alignment: .leading)
        words(fact.text, size: 13, weight: .medium, ink: theme.ink)
      }
    } else {
      VStack(alignment: .leading, spacing: 3) {
        label(fact.label)
        switch fact.look {
        case .row: words(fact.text, size: 13, weight: .medium, ink: theme.ink)
        case .quote: quote(fact.text)
        case .term: words(fact.text, size: 18, weight: .bold, ink: theme.ink)
        case .guess: words(fact.text, size: 13, weight: .regular, ink: theme.ink)
        }
      }
    }
  }

  /// Their own words, whole: a long speech scrolls, so that what Sosia made of it stays in sight.
  @ViewBuilder private func quote(_ text: String) -> some View {
    let all = words("“\(text)”", size: 13, weight: .regular, ink: theme.ink)
    if AskedFact.linesShown(text) > AskedFact.quoteLines {
      ScrollView { all.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 14) }
        .frame(height: 112)
        .mask(
          LinearGradient(
            stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 1)], startPoint: .top,
            endPoint: .bottom))
      label("\(text.split(whereSeparator: \.isWhitespace).count) words. All of them are sent; scroll to read on")
    } else {
      all
    }
  }

  private func label(_ text: String) -> some View { words(text, size: 12, weight: .regular, ink: theme.ink2) }

  private func words(_ text: String, size: CGFloat, weight: Font.Weight, ink: RGBA) -> some View {
    Text(verbatim: text)
      .font(.system(size: size, weight: weight))
      .foregroundStyle(ink.color)
      .lineSpacing(1.5)
      .fixedSize(horizontal: false, vertical: true)
  }
}
