import SwiftUI
import WidgetFacts

/// Things to say to Sosia, round its orb (plan 96, docs/design/help-card, 5). One that needs something turned on first is amber,
/// and says what. It is dark by day and by night: the orb's light is what it is about.
struct IdeasView: View {
  let ideas: [WidgetCard.Idea]
  let model: WidgetModel
  let act: (WidgetCard.Button.Action) -> Void

  private typealias Look = Tokens.Ideas

  var body: some View {
    let height = Look.height(ideas.count)
    ZStack(alignment: .topLeading) {
      Look.sky(model.theme).color
      orb.position(x: Look.centre, y: height / 2)
      Circle().strokeBorder(model.theme.glow.color.opacity(0.4), lineWidth: 1.5)
        .frame(width: 2 * Look.ring, height: 2 * Look.ring)
        .position(x: Look.centre, y: height / 2)
      ForEach(Array(ideas.enumerated()), id: \.element.id) { place, idea in
        let dot = Look.dot(place, of: ideas.count)
        row(idea)
          .frame(width: Look.width - dot.x - 12 + Look.dotRoom / 2, height: Look.step, alignment: .leading)
          .offset(x: dot.x - Look.dotRoom / 2, y: dot.y - Look.step / 2)
      }
    }
    .frame(width: Look.width, height: height)
    .clipped()
    // The sky is the card: its own padding is taken back.
    .padding(.horizontal, -Tokens.Widget.padding.left)
    .padding(.vertical, -Tokens.Widget.padding.top)
  }

  private var orb: some View {
    Group {
      if let orb = model.orb {
        Image(nsImage: orb).resizable().interpolation(.high)
      } else {
        Circle().fill(model.theme.body.color)
      }
    }
    .frame(width: Look.orb, height: Look.orb)
    .shadow(color: model.theme.body.color.opacity(0.6), radius: 40)
    .accessibilityHidden(true)
  }

  private func row(_ idea: WidgetCard.Idea) -> some View {
    let isPointed = model.pointed == idea.id
    return HStack(spacing: isPointed && !model.reduceMotion ? 11 : 6) {
      dot(isOff: idea.needs != nil).frame(width: Look.dotRoom, height: Look.dotRoom)
      VStack(alignment: .leading, spacing: 1) {
        Text("“\(idea.words)”")
          .font(.system(size: 16.5, weight: .semibold)).kerning(-0.15)
          .foregroundStyle(isPointed || model.increaseContrast ? .white : Look.ink.color)
          .lineLimit(2).minimumScaleFactor(0.85)
        if let needs = idea.needs {
          Text(needs).font(.system(size: 12.5, weight: .medium)).underline(isPointed).foregroundStyle(Look.off.color)
        }
      }
    }
    .animation(model.reduceMotion ? nil : .easeOut(duration: 0.18), value: isPointed)
    .frame(maxHeight: .infinity)
    .contentShape(Rectangle())
    // Not a button: the card is dragged by its rows too.
    .onTapGesture { act(.idea(idea.id)) }
    .onHover { isIn in
      if isIn { model.pointed = idea.id } else if model.pointed == idea.id { model.pointed = nil }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel([idea.words, idea.needs].compactMap(\.self).joined(separator: " "))
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { act(.idea(idea.id)) }
  }

  private func dot(isOff: Bool) -> some View {
    let colour = isOff ? Look.off : model.theme.body
    return Circle()
      .fill(
        RadialGradient(
          colors: [isOff ? colour.color : model.theme.light.color, colour.color], center: UnitPoint(x: 0.35, y: 0.3),
          startRadius: 0, endRadius: 9)
      )
      .frame(width: 13, height: 13)
      .background { Circle().fill(colour.color.opacity(0.28)).frame(width: 23, height: 23) }
  }
}
