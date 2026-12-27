import AppKit
import SwiftUI
import WidgetFacts

/// The sizes of an agent's own card, measured as it is drawn (plan 87): the island must know a card's height before it
/// shows it.
enum AgentFaceMetrics {
  static let titleFont = NSFont.systemFont(ofSize: 24, weight: .semibold)
  nonisolated static var lineFont: NSFont { .systemFont(ofSize: 16, weight: .semibold) }
  static let buttonFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
  static let logo: CGFloat = 92
  static let lineGap: CGFloat = 10
  static let latestGap: CGFloat = 3
  static let latestFont = NSFont.systemFont(ofSize: 13)
  static let barGap: CGFloat = 11
  static let bar: CGFloat = 4
  static let buttonsGap: CGFloat = 13
  static let button: CGFloat = 30
  static let buttonGap: CGFloat = 7
  static let buttonPadding: CGFloat = 14
  nonisolated static let mostLines = 9

  nonisolated static var width: CGFloat { Tokens.Widget.agentsWidth }
  nonisolated static var inset: CGFloat { Tokens.Agents.inset }
  nonisolated static var textWidth: CGFloat { width - 2 * inset }

  static func lineHeight(_ text: String) -> CGFloat {
    let one = JobCardMetrics.lineHeight(lineFont)
    return min(max(textHeight(text).rounded(.up), one), CGFloat(mostLines) * one)
  }

  /// How many rows a line takes, all of it.
  nonisolated static func rows(_ text: String) -> Int {
    Int((textHeight(text) / max(textHeight("x"), 1)).rounded(.up))
  }

  nonisolated private static func textHeight(_ text: String) -> CGFloat {
    (text as NSString).boundingRect(
      with: CGSize(width: textWidth, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin],
      attributes: [.font: lineFont]
    ).height
  }

  static func buttonRows(_ titles: [String]) -> Int {
    let widths = titles.map { IslandMetrics.textWidth($0, buttonFont) + 2 * buttonPadding }
    return ButtonWrap.rows(widths, in: textWidth, gap: buttonGap).count
  }

  static func size(_ face: AgentFace, line: String, asks: Bool, buttons: [String]) -> CGSize {
    let rows = CGFloat(buttonRows(buttons))
    var height = inset + logo + lineGap + lineHeight(line)
    if face.latest != nil, !asks { height += latestGap + JobCardMetrics.lineHeight(latestFont) }
    if face.steps > 0 { height += barGap + bar }
    if rows > 0 { height += buttonsGap + rows * button + (rows - 1) * buttonGap }
    return CGSize(width: width, height: (height + inset).rounded(.up))
  }
}

/// An agent's own card (plan 87, docs/design/agent-cards/big-mark.html): its logo whole and large on a tint of its colour,
/// what the work is called, what it is doing, and how far it is. Amber all over while it waits for the owner. Nothing on it
/// moves by itself.
struct AgentFaceView: View {
  let title: String
  let line: String
  let face: AgentFace
  let asks: Bool
  let isNight: Bool
  let isContrasty: Bool
  /// The buttons, the main one first.
  let buttons: [String]
  /// Whether the first stands out: a lone Stop doesn't.
  var hasMain = true
  /// A click on a button, by its place in `buttons`.
  let press: (Int) -> Void

  private typealias Look = Tokens.Agents
  private typealias Size = AgentFaceMetrics

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .top, spacing: 8) {
        VStack(alignment: .leading, spacing: 3) {
          Text(title).font(Font(Size.titleFont as CTFont)).tracking(-0.48).lineLimit(2).minimumScaleFactor(0.7)
            .accessibilityAddTraits(.isHeader)
          TimelineView(.periodic(from: face.began ?? .now, by: 60)) { context in
            Text(face.small(context.date)).font(.system(size: 13)).lineLimit(2)
              .foregroundStyle(tone(isContrasty ? Look.ink : Look.soft))
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        logo.frame(width: Size.logo, height: Size.logo).accessibilityHidden(true)
      }
      .frame(height: Size.logo, alignment: .top)
      Text(line).font(Font(Size.lineFont as CTFont)).lineLimit(Size.mostLines)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Size.lineHeight(line), alignment: .topLeading)
        .padding(.top, Size.lineGap)
      // While it waits for the owner, only the question counts.
      if let latest = face.latest, !asks {
        TimelineView(.periodic(from: latest.ended ?? latest.began, by: 10)) { context in
          let (what, time) = latest.parts(context.date)
          HStack(spacing: 0) {
            Text(what).lineLimit(1).truncationMode(.tail)
            Text(time).fixedSize()
          }
          .font(Font(Size.latestFont as CTFont))
          .accessibilityElement(children: .combine)
          .foregroundStyle(tone(isContrasty ? Look.ink : Look.soft))
        }
        .frame(height: JobCardMetrics.lineHeight(Size.latestFont))
        .padding(.top, Size.latestGap)
      }
      if face.steps > 0 { bar.padding(.top, Size.barGap) }
      if !buttons.isEmpty {
        ButtonRows(spacing: Size.buttonGap, width: Size.textWidth) {
          ForEach(Array(buttons.enumerated()), id: \.offset) { index, title in button(title, index) }
        }
        .padding(.top, Size.buttonsGap)
      }
    }
    .foregroundStyle(tone(Look.ink))
    .padding(Size.inset)
    .frame(width: Size.width, alignment: .topLeading)
    .background(tint)
    .accessibilityElement(children: .contain)
  }

  @ViewBuilder private var logo: some View {
    if let image = AgentLogo.image(face.mark, isNight: isNight) {
      Image(nsImage: image).resizable().interpolation(.high)
    }
  }

  /// One piece a step.
  private var bar: some View {
    HStack(spacing: 4) {
      ForEach(0..<min(face.steps, 24), id: \.self) { index in
        let isDone = index < face.done * min(face.steps, 24) / face.steps
        Capsule().fill(accent.opacity(isDone ? 1 : 0.25))
      }
    }
    .frame(height: Size.bar)
    .accessibilityElement()
    .accessibilityLabel("\(face.done) of \(face.steps) steps done")
  }

  private func button(_ title: String, _ index: Int) -> some View {
    let isMain = hasMain && index == 0
    return Button {
      press(index)
    } label: {
      Text(title).font(Font(Size.buttonFont as CTFont)).lineLimit(1)
        .foregroundStyle(isMain ? tone(Look.onMain) : tone(Look.ink))
        .padding(.horizontal, Size.buttonPadding)
        .frame(height: Size.button)
        .background(Capsule().fill(isMain ? tone(Look.ink) : tone(Look.button)))
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
  }

  var tint: Color {
    asks ? tone(Look.asks) : RGBA(isNight ? face.mark.night : face.mark.day).color
  }

  private var accent: Color {
    asks && isNight ? Look.asksBar.color : RGBA(isNight ? face.mark.nightBar : face.mark.dayBar).color
  }

  private func tone(_ pair: (day: RGBA, night: RGBA)) -> Color { (isNight ? pair.night : pair.day).color }
}

/// The agents' logos as pictures, each made once.
enum AgentLogo {
  private static var made: [String: NSImage] = [:]

  static func image(_ mark: WidgetCard.AgentMark, isNight: Bool) -> NSImage? {
    let night = isNight ? mark.nightLogo : nil
    let key = mark.name + (night == nil ? "" : " at night")
    if let image = made[key] { return image }
    let image = NSImage(data: night ?? mark.logo)
    made[key] = image
    return image
  }
}
