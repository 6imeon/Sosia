import SwiftUI
import Widgets

/// The ways to get somewhere, side by side, and the one in view with its map and steps (plan 58).
struct TripView: View {
  let trip: Trip
  let model: WidgetModel
  let act: (WidgetCard.Button.Action) -> Void
  let refit: () -> Void

  private typealias Look = Tokens.Widget

  /// The owner's choice, while it is still there.
  private var way: Trip.Way? { trip.ways.first { $0.kind == model.way && $0.minutes != nil } ?? trip.way }

  var body: some View {
    VStack(alignment: .leading, spacing: Look.gap) {
      if trip.ways.count > 1 { ways }
      if let way { shown(way) }
    }
  }

  private var ways: some View {
    HStack(spacing: 3) {
      ForEach(trip.ways) { way in
        let isShown = way.kind == self.way?.kind
        Button {
          model.way = way.kind
          refit()
        } label: {
          VStack(spacing: 0) {
            Text(way.minutes.map { Trip.minutes($0) } ?? "…")
              .font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(Look.ink.color)
            Text(way.title).font(.system(size: 12)).foregroundStyle(Look.soft.color)
          }
          .lineLimit(1).minimumScaleFactor(0.8)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 6)
          .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
              .fill(isShown ? Look.blue.color.opacity(0.25) : .clear)
          )
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(way.minutes == nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isShown ? .isSelected : [])
      }
    }
    .padding(3)
    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Look.button.color.opacity(0.55)))
  }

  @ViewBuilder private func shown(_ way: Trip.Way) -> some View {
    HStack(spacing: 14) {
      Text(way.minutes.map { Trip.minutes($0) } ?? "…")
        .font(.system(size: 38, weight: .semibold)).tracking(-1.1).monospacedDigit()
        .lineLimit(1).minimumScaleFactor(0.5).layoutPriority(1)
      Text(way.details.joined(separator: "\n")).foregroundStyle(Look.soft.color)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .accessibilityElement(children: .combine)
    if way.legs.contains(where: { $0.line.count > 1 }) { map(way) }
    // On foot, by bike and by car the figure says it all.
    if way.legs.count > 1 { steps(way.legs) }
    if let notice = way.notice {
      Label(notice, systemImage: "exclamationmark.triangle").font(.system(size: 12.5)).foregroundStyle(Look.soft.color)
    }
    if !way.buttons.isEmpty { WidgetButtons(buttons: way.buttons, act: act) }
    if !way.source.isEmpty { SourceView(source: way.source, page: way.sourcePage, act: act) }
  }

  /// Its room is there before the picture is, so nothing moves when it comes.
  private func map(_ way: Trip.Way) -> some View {
    ZStack {
      Look.button.color.opacity(0.4)
      if let map = way.map {
        Image(decorative: map.image, scale: 2).resizable().transition(.opacity)
      }
    }
    .aspectRatio(MapPicture.size, contentMode: .fit)
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    .animation(model.reduceMotion ? nil : .easeOut(duration: Look.partFade), value: way.map)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("A map of the way")
  }

  private func steps(_ legs: [Trip.Leg]) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      ForEach(Array(legs.prefix(model.mostLegs).enumerated()), id: \.offset) { _, leg in
        HStack(alignment: .top, spacing: 10) {
          Capsule()
            .fill(leg.colour.map { RGBA($0).color } ?? Look.faint.color.opacity(0.6))
            .frame(width: 4)
          VStack(alignment: .leading, spacing: 0) {
            Text(leg.name).fontWeight(.semibold)
            Text(leg.words).font(.system(size: 12.5)).foregroundStyle(Look.soft.color)
          }
          Spacer(minLength: 8)
          Text(Trip.minutes(leg.minutes)).monospacedDigit().foregroundStyle(Look.soft.color)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
      }
      if legs.count > model.mostLegs {
        Text("and \(legs.count - model.mostLegs) more").font(.system(size: 12.5)).foregroundStyle(Look.faint.color)
      }
    }
  }
}

/// What leaves next, with its wait kept right while it shows.
struct DeparturesView: View {
  let departures: [Departure]

  var body: some View {
    TimelineView(.periodic(from: .now, by: 10)) { context in
      Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
        ForEach(Array(departures.enumerated()), id: \.offset) { index, departure in
          if index > 0 {
            Rectangle().fill(Tokens.Widget.hairline.color).frame(height: 1).gridCellUnsizedAxes(.horizontal)
          }
          row(departure, at: context.date)
        }
      }
    }
  }

  private func row(_ departure: Departure, at now: Date) -> some View {
    let wait = departure.wait(now)
    let fill = departure.colour ?? 0x5A6272
    return GridRow {
      Text(departure.line)
        .font(.system(size: 13, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
        .foregroundStyle(Self.isPale(fill) ? Tokens.Widget.onBlue.color : .white)
        .padding(.horizontal, 7).padding(.vertical, 3)
        .frame(minWidth: 44, maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(RGBA(fill).color))
        .frame(maxWidth: 96).fixedSize(horizontal: true, vertical: false)
      VStack(alignment: .leading, spacing: 0) {
        Text(departure.to).lineLimit(1)
        if let platform = departure.platform {
          Text(platform).font(.system(size: 12)).foregroundStyle(Tokens.Widget.faint.color).lineLimit(1)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Text(wait ?? "Gone").fontWeight(.semibold).monospacedDigit()
    }
    .opacity(wait == nil ? 0.45 : 1)
    .accessibilityElement(children: .combine)
  }

  /// Dark words on a pale colour.
  static func isPale(_ colour: UInt32) -> Bool {
    let part = { (shift: UInt32) in Double(colour >> shift & 0xFF) }
    return 0.299 * part(16) + 0.587 * part(8) + 0.114 * part(0) > 150
  }
}
