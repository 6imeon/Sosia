import SwiftUI
import WidgetFacts

/// The widgets about the owner's own day (plan 59): a timer, a list to tick, events and a flight.

/// A ring that empties, and what is left.
struct TimerView: View {
  @Environment(\.widgetInks) private var inks
  let timer: Countdown

  private static let size: CGFloat = 74

  var body: some View {
    TimelineView(.animation(minimumInterval: 0.5, paused: timer.isPaused)) { context in
      let left = timer.left(context.date)
      HStack(spacing: 18) {
        ZStack {
          Circle().stroke(inks.track.color, lineWidth: 6)
          Circle().trim(from: 0, to: timer.total > 0 ? left / timer.total : 0)
            .stroke(inks.accent.color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
            .rotationEffect(.degrees(-90))
        }
        .frame(width: Self.size - 6, height: Self.size - 6)
        .frame(width: Self.size, height: Self.size)
        Text(left > 0 ? Countdown.clock(left) : "Time’s up")
          .font(.system(size: 36, weight: .semibold)).tracking(-0.7).monospacedDigit()
          .lineLimit(1).minimumScaleFactor(0.6)
          .foregroundStyle(timer.isPaused ? inks.soft.color : inks.ink.color)
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(
        left > 0 ? "\(Countdown.clock(left)) left" + (timer.isPaused ? ", paused" : "") : "Time’s up")
    }
  }
}

struct TicksView: View {
  @Environment(\.widgetInks) private var inks
  let ticks: [WidgetCard.Tick]
  let model: WidgetModel

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(Array(ticks.enumerated()), id: \.offset) { index, tick in
        // The owner's clicks turn over what the model wrote.
        let isDone = tick.isDone != model.ticked.contains(tick.id)
        Button {
          model.ticked.formSymmetricDifference([tick.id])
        } label: {
          HStack(alignment: .firstTextBaseline, spacing: 11) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
              .font(.system(size: 16))
              .foregroundStyle(isDone ? inks.onAccent.color : inks.faint.color, inks.accent.color)
            Text(tick.words)
              .strikethrough(isDone)
              .foregroundStyle(isDone ? inks.faint.color : inks.ink.color)
              .multilineTextAlignment(.leading)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          .padding(.vertical, 6)
          .overlay(alignment: .bottom) { Rectangle().fill(inks.accent.opacity(0.22).color).frame(height: 1) }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tick.words)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isDone ? "Ticked" : "Not ticked")
      }
    }
  }
}

struct EventsView: View {
  @Environment(\.widgetInks) private var inks
  let events: [WidgetCard.Event]

  var body: some View {
    Grid(alignment: .topLeading, horizontalSpacing: 11, verticalSpacing: 12) {
      ForEach(Array(events.enumerated()), id: \.offset) { _, event in
        GridRow {
          Text(event.time).foregroundStyle(inks.soft.color).monospacedDigit().fixedSize()
          HStack(spacing: 11) {
            Capsule().fill(RGBA(event.colour).color)
              // A pale calendar needs an edge on white.
              .overlay { Capsule().strokeBorder(.black.opacity(0.28), lineWidth: 0.5) }
              .frame(width: 5)
            VStack(alignment: .leading, spacing: 0) {
              Text(event.title).fontWeight(.semibold).lineLimit(2)
              if let detail = event.detail {
                Text(detail).font(.system(size: 12)).foregroundStyle(inks.faint.color).lineLimit(1)
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }
          .fixedSize(horizontal: false, vertical: true)
        }
        .opacity(event.isPast ? 0.6 : 1)
        .accessibilityElement(children: .combine)
      }
    }
  }
}

struct FlightView: View {
  @Environment(\.widgetInks) private var inks
  let flight: WidgetCard.Flight

  private typealias Look = Tokens.Widget

  var body: some View {
    VStack(alignment: .leading, spacing: Look.gap) {
      Text(flight.status).fontWeight(.semibold).foregroundStyle(flight.isTrouble ? inks.amber.color : inks.soft.color)
      HStack(spacing: 14) {
        end(flight.from, "Leaves")
        HStack(spacing: 6) {
          Capsule().fill(inks.accent.color).frame(height: 2)
          Image(systemName: "airplane").font(.system(size: 16))
          Capsule().fill(inks.track.color).frame(height: 2)
        }
        .accessibilityHidden(true)
        end(flight.to, "Lands")
      }
    }
  }

  private func end(_ end: WidgetCard.Flight.End, _ name: String) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(end.time).font(.system(size: 27, weight: .semibold)).monospacedDigit()
      Text(end.code + (end.was.map { ", was \($0)" } ?? "")).font(.system(size: 12)).foregroundStyle(inks.faint.color)
    }
    .fixedSize()
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(name) \(end.code) at \(end.time)" + (end.was.map { ", was \($0)" } ?? ""))
  }
}

/// What each price is for, and the price, large.
struct FaresView: View {
  @Environment(\.widgetInks) private var inks
  let fares: [WidgetCard.Fare]

  var body: some View {
    VStack(spacing: 0) {
      ForEach(Array(fares.enumerated()), id: \.offset) { index, fare in
        if index > 0 { Rectangle().fill(inks.hairline.color).frame(height: 0.5) }
        HStack(spacing: 12) {
          VStack(alignment: .leading, spacing: 1) {
            Text(fare.airline).fontWeight(.semibold).lineLimit(1)
            Text("\(fare.detail). \(fare.site)").font(.system(size: 12)).foregroundStyle(inks.faint.color)
              .lineLimit(2).fixedSize(horizontal: false, vertical: true)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          Text(fare.price).font(.system(size: 18, weight: .semibold)).monospacedDigit().fixedSize()
        }
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
      }
    }
  }
}
