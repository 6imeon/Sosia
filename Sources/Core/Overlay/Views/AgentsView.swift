import AppKit
import SwiftUI
import WidgetFacts

/// What is at work for the owner, a row each (plan 87, docs/design/agent-cards/big-mark.html): its name, what it is
/// doing, and whose it is by the logo. A row that waits for the owner is amber.
struct AgentsView: View {
  let agents: WidgetCard.Agents
  let model: WidgetModel
  let act: (WidgetCard.Button.Action) -> Void

  private typealias Look = Tokens.Agents

  var body: some View {
    VStack(spacing: 0) {
      ForEach(agents.rows) { agent in
        row(agent).overlay(alignment: .top) { if agent.id != agents.rows.first?.id { line } }
      }
      if agents.more > 0 {
        Text("and \(agents.more) more")
          .font(.system(size: 13)).foregroundStyle(tone(Look.soft))
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, Look.inset).padding(.vertical, 9)
          .background(tone(Look.own))
          .overlay(alignment: .top) { line }
      }
    }
    // The rows are the card: its own padding is taken back.
    .padding(.horizontal, -Tokens.Widget.padding.left)
    .padding(.vertical, -Tokens.Widget.padding.top)
  }

  private func row(_ agent: WidgetCard.Agent) -> some View {
    let isPointed = agent.opens != nil && model.pointed == agent.id
    return HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 1) {
        Text(agent.name).font(.system(size: 14, weight: .semibold))
        Text(isPointed ? "Open \(agent.opens ?? "")" : agent.line)
          .font(.system(size: 13)).underline(isPointed)
          .foregroundStyle(tone(model.increaseContrast ? Look.ink : Look.soft))
      }
      .lineLimit(1)
      .frame(maxWidth: .infinity, alignment: .leading)
      logo(agent.mark).frame(width: Look.logo, height: Look.logo)
    }
    .foregroundStyle(tone(Look.ink))
    .padding(.leading, Look.inset).padding(.trailing, 14)
    .frame(height: Look.row)
    .background(tint(agent))
    .contentShape(Rectangle())
    // Not a button: the card is dragged by its rows too.
    .onTapGesture { if agent.opens != nil { act(.agent(agent.id)) } }
    .onHover { isIn in
      if isIn { model.pointed = agent.id } else if model.pointed == agent.id { model.pointed = nil }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(agent.name), \(agent.mark?.name ?? "Sosia"). \(agent.line)")
    .accessibilityAddTraits(agent.opens == nil ? [] : .isButton)
    .accessibilityAction { if agent.opens != nil { act(.agent(agent.id)) } }
  }

  @ViewBuilder private func logo(_ mark: WidgetCard.AgentMark?) -> some View {
    if let mark {
      if let image = AgentLogo.image(mark, isNight: model.isNight) {
        Image(nsImage: image).resizable().interpolation(.high)
      }
    } else if let orb = model.orb {
      Image(nsImage: orb).resizable().interpolation(.high)
    } else {
      Circle().fill(Theme.day.body.color)
    }
  }

  private var line: some View { tone(Look.line).frame(height: 1) }

  private func tint(_ agent: WidgetCard.Agent) -> Color {
    if agent.asks { return tone(Look.asks) }
    guard let mark = agent.mark else { return tone(Look.own) }
    return RGBA(model.isNight ? mark.night : mark.day).color
  }

  private func tone(_ pair: (day: RGBA, night: RGBA)) -> Color { (model.isNight ? pair.night : pair.day).color }
}
