import SwiftUI
import WidgetFacts

/// The ways to get somewhere, side by side, and the one in view with its map and steps (plan 58).
struct TripView: View {
  @Environment(\.widgetInks) private var inks
  let trip: Trip
  let model: WidgetModel
  let act: (WidgetCard.Button.Action) -> Void
  let refit: () -> Void

  private typealias Look = Tokens.Widget

  private var way: Trip.Way? { model.way(of: trip) }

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
              .font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(inks.ink.color)
            Text(way.title).font(.system(size: 12)).foregroundStyle(inks.soft.color)
          }
          .lineLimit(1).minimumScaleFactor(0.8)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 6)
          .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
              .fill(isShown ? inks.chosen.color : .clear)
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
    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(inks.button.color))
  }

  @ViewBuilder private func shown(_ way: Trip.Way) -> some View {
    HStack(spacing: 14) {
      Text(way.minutes.map { Trip.minutes($0) } ?? "…")
        .font(.system(size: 38, weight: .semibold)).tracking(-1.1).monospacedDigit()
        .lineLimit(1).minimumScaleFactor(0.5).layoutPriority(1)
      Text(way.details.joined(separator: "\n")).foregroundStyle(inks.soft.color)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .accessibilityElement(children: .combine)
    // On foot, by bike and by car the figure says it all.
    if way.legs.count > 1 { steps(way.legs) }
    if let notice = way.notice {
      Label(notice, systemImage: "exclamationmark.triangle").font(.system(size: 12.5)).foregroundStyle(inks.soft.color)
    }
    if !way.buttons.isEmpty { WidgetButtons(buttons: way.buttons, act: act) }
    if !way.source.isEmpty { SourceView(source: way.source, page: way.sourcePage, act: act) }
  }

  private func steps(_ legs: [Trip.Leg]) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      ForEach(Array(legs.prefix(model.mostLegs).enumerated()), id: \.offset) { _, leg in
        HStack(alignment: .top, spacing: 10) {
          Capsule()
            .fill(leg.colour.map { RGBA($0).color } ?? inks.faint.color.opacity(0.6))
            // Yellow and white lines need an edge on white.
            .overlay { if leg.colour != nil { Capsule().strokeBorder(.black.opacity(0.28), lineWidth: 0.5) } }
            .frame(width: 5)
          VStack(alignment: .leading, spacing: 0) {
            Text(leg.name).fontWeight(.semibold)
            Text(leg.words).font(.system(size: 12.5)).foregroundStyle(inks.soft.color)
          }
          Spacer(minLength: 8)
          Text(Trip.minutes(leg.minutes)).monospacedDigit().foregroundStyle(inks.soft.color)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
      }
      if legs.count > model.mostLegs {
        Text("and \(legs.count - model.mostLegs) more").font(.system(size: 12.5)).foregroundStyle(inks.faint.color)
      }
    }
  }
}

/// The way on its map, from edge to edge of the card. Its room is there before the picture is, so nothing moves when it
/// comes.
struct TripMap: View {
  let way: Trip.Way
  let reduceMotion: Bool

  var body: some View {
    ZStack {
      // The land's own colour on Apple's map.
      RGBA(0xF3F1EA).color
      if let map = way.map {
        Image(decorative: map.image, scale: 2).resizable().transition(.opacity)
      } else if !way.hasLine, way.minutes != nil {
        Text("No map for this way").font(.system(size: 12.5)).foregroundStyle(WidgetInks.light.faint.color)
      }
    }
    .aspectRatio(MapPicture.size, contentMode: .fit)
    .animation(reduceMotion ? nil : .easeOut(duration: Tokens.Widget.partFade), value: way.map)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(way.hasLine ? "A map of the way" : "No map for this way")
  }
}

/// What leaves next, with its wait kept right while it shows.
struct DeparturesView: View {
  @Environment(\.widgetInks) private var inks
  let departures: [Departure]

  var body: some View {
    TimelineView(.periodic(from: .now, by: 10)) { context in
      Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
        ForEach(Array(departures.enumerated()), id: \.offset) { index, departure in
          if index > 0 {
            Rectangle().fill(inks.hairline.color).frame(height: 1).gridCellUnsizedAxes(.horizontal)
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
        .foregroundStyle(Self.isPale(fill) ? RGBA(0x10131A).color : .white)
        .padding(.horizontal, 7).padding(.vertical, 3)
        .frame(minWidth: 44, maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(RGBA(fill).color))
        // A black line, such as the Northern, needs an edge on the board.
        .overlay {
          RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.3), lineWidth: 1)
        }
        .frame(maxWidth: 96).fixedSize(horizontal: true, vertical: false)
      VStack(alignment: .leading, spacing: 0) {
        Text(departure.to).lineLimit(1)
        if let platform = departure.platform {
          Text(platform).font(.system(size: 12)).foregroundStyle(inks.faint.color).lineLimit(1)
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
