import SwiftUI
import WidgetFacts

/// A widget on screen: its content, and what the owner has done to it since.
@Observable
final class WidgetModel {
  var widget: WidgetCard
  /// More of it is coming: parts fade in as they land.
  var isOpen = false
  var increaseContrast = false
  var reduceMotion = false
  /// The amount the slider is on, once moved.
  var amount: Double?
  /// The way to travel the owner clicked.
  var way: Trip.Way.Kind?
  /// The most steps of a trip that show. Fewer on a small screen.
  var mostLegs = legs
  /// The things on a list the owner has turned over, by their words.
  var ticked: Set<Int> = []
  static let legs = 7
  /// What plays a camera's live picture.
  var player: NSView?
  /// The agents' card follows the system's day and night (plan 87).
  var isNight = false
  /// Sosia's orb in the owner's colour, for its own tasks, once drawn.
  var orb: NSImage?
  /// The orb's colours, for the card of things to say (plan 96).
  var theme = Theme.day
  /// The older claim of a video the owner clicked (plan 119).
  var opened: Int?
  /// The agent, or the thing to say, the pointer is on.
  var pointed: String?

  init(_ widget: WidgetCard = WidgetCard("")) { self.widget = widget }

  /// The owner's choice, while it is still there.
  func way(of trip: Trip) -> Trip.Way? { trip.ways.first { $0.kind == way && $0.minutes != nil } ?? trip.way }
}

/// A widget with example facts, for the Settings preview. Its buttons do nothing.
public struct WidgetPicture: View {
  private let model: WidgetModel

  public init(_ widget: WidgetCard) { model = WidgetModel(widget) }

  public var body: some View {
    SizedWidget(model: model, content: WidgetView(model: model)).allowsHitTesting(false)
  }

  public static func width(of widget: WidgetCard) -> CGFloat { Tokens.Widget.width(of: widget) }
}

/// Draws a widget (plan 57, docs/design/widgets-all.html).
struct WidgetView: View {
  let model: WidgetModel
  var act: (WidgetCard.Button.Action) -> Void = { _ in }
  var close: (() -> Void)?
  /// The owner changed something that changes the card's height.
  var refit: () -> Void = {}
  /// The owner drags the card, by any part of it that isn't a control: where the press began, and true once they let go.
  var drag: (_ start: CGPoint, _ isOver: Bool) -> Void = { _, _ in }

  private typealias Look = Tokens.Widget

  private var scene: WidgetScene { WidgetScene(model.widget, isNight: model.isNight) }
  private var inks: WidgetInks { scene.inks }

  var body: some View {
    let widget = model.widget
    let shape = RoundedRectangle(cornerRadius: Look.radius, style: .continuous)
    VStack(alignment: .leading, spacing: Look.gap) {
      top
      ForEach(Array(widget.blocks.enumerated()), id: \.offset) { _, block in
        BlockView(block: block, model: model, act: act, refit: refit).transition(.opacity)
      }
      if !widget.buttons.isEmpty, widget.ask == nil { WidgetButtons(buttons: widget.buttons, act: act) }
      if let source = widget.source { SourceView(source: source, page: widget.sourcePage, act: act) }
    }
    .font(.system(size: 14))
    .foregroundStyle(inks.ink.color)
    .environment(\.widgetInks, inks)
    .fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(
      EdgeInsets(
        top: Look.padding.top, leading: Look.padding.left, bottom: Look.padding.bottom, trailing: Look.padding.right)
    )
    .animation(model.isOpen && !model.reduceMotion ? .easeOut(duration: Look.partFade) : nil, value: widget.blocks)
    .background { WidgetBackdrop(scene: scene, hasArt: !model.increaseContrast, timer: widget.timer) }
    .clipShape(shape)
    .overlay {
      shape.strokeBorder(
        model.increaseContrast ? inks.soft.color : inks.hairline.color, lineWidth: model.increaseContrast ? 1 : 0.5)
    }
    .contentShape(shape)
    // The panel moves under the pointer, so only the pointer's place on the screen counts, not the gesture's.
    .gesture(
      DragGesture(minimumDistance: Look.dragStart, coordinateSpace: .global)
        .onChanged { drag($0.startLocation, false) }.onEnded { drag($0.startLocation, true) }
    )
    .overlay(alignment: .topTrailing) { closeButton }
    .environment(\.colorScheme, inks.isDark ? .dark : .light)
  }

  /// The way in view, on a trip with any map to show: the map's room stays, so the ways under it don't move from the
  /// pointer as the owner goes from one to another.
  private var mapped: Trip.Way? {
    guard let trip = model.widget.trip, trip.ways.contains(where: \.hasLine) else { return nil }
    return model.way(of: trip)
  }

  /// The title, on whatever the scene has at its top.
  @ViewBuilder private var top: some View {
    let title = model.widget.title
    if model.widget.paper != nil || model.widget.watch != nil {
      EmptyView()
    } else if let way = mapped {
      TripMap(way: way, reduceMotion: model.reduceMotion)
        .overlay(alignment: .topLeading) {
          if !title.isEmpty {
            heading(title).padding(.horizontal, 11).padding(.vertical, 6)
              .background(plate(RoundedRectangle(cornerRadius: 8, style: .continuous)))
              .padding(12)
              .padding(.trailing, close == nil ? 0 : Look.closeSize + 8)
          }
        }
        .padding(.horizontal, -Look.padding.left)
        .padding(.top, -Look.padding.top)
    } else if let band = scene.band, !title.isEmpty {
      heading(title)
        .foregroundStyle(band.ink.color)
        .padding(.trailing, close == nil ? 0 : Look.closeSize)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(
          EdgeInsets(top: Look.padding.top, leading: Look.padding.left, bottom: 13, trailing: Look.padding.right)
        )
        .background(band.fill.color)
        .padding(.horizontal, -Look.padding.left)
        .padding(.top, -Look.padding.top)
    } else if !title.isEmpty {
      heading(title)
        .padding(
          .trailing, scene == .clock ? WidgetArt.clockRadius - Look.padding.right : close == nil ? 0 : Look.closeSize)
    }
  }

  private func heading(_ title: String) -> some View {
    Text(title).font(.system(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
  }

  /// White, to lift what is over a map off it.
  private func plate(_ shape: some Shape) -> some View {
    shape.fill(.white).shadow(color: .black.opacity(0.22), radius: 2, y: 1)
  }

  @ViewBuilder private var closeButton: some View {
    if let close {
      let isOnMap = mapped != nil
      let isOnAgents = Look.isAgents(model.widget)
      Button(action: close) {
        Image(systemName: "xmark")
          .font(.system(size: 9, weight: .bold))
          .foregroundStyle((model.widget.ideas != nil ? Tokens.Ideas.ink : scene.band?.ink ?? inks.soft).color)
          .frame(width: Look.closeSize, height: Look.closeSize)
          // Solid, over a map or a clock's marks.
          .background {
            if isOnMap || isOnAgents || scene == .clock {
              plate(Circle())
            } else {
              Circle().fill(model.widget.ideas != nil ? .white.opacity(0.16) : inks.button.color)
            }
          }
          .contentShape(Circle())
      }
      .buttonStyle(.plain)
      .padding(isOnAgents ? 0 : isOnMap ? 15 : 12)
      .offset(x: isOnAgents ? Tokens.Agents.closeOver : 0, y: isOnAgents ? -Tokens.Agents.closeOver : 0)
      .accessibilityLabel(model.widget.stay == .own && model.widget.ask == nil ? "Stop" : "Close")
    }
  }
}

/// Who the facts came from. A click opens their page, when they ask for one.
struct SourceView: View {
  let source: String
  let page: URL?
  let act: (WidgetCard.Button.Action) -> Void

  var body: some View {
    if let page {
      Button {
        act(.open(page))
      } label: {
        Text(source).underline()
      }
      .buttonStyle(.plain).modifier(Small())
    } else {
      Text(source).modifier(Small())
    }
  }

  private struct Small: ViewModifier {
    @Environment(\.widgetInks) private var inks
    func body(content: Content) -> some View {
      content.font(.system(size: 11.5)).foregroundStyle(inks.faint.color)
    }
  }
}

struct WidgetButtons: View {
  @Environment(\.widgetInks) private var inks
  let buttons: [WidgetCard.Button]
  let act: (WidgetCard.Button.Action) -> Void

  var body: some View {
    HStack(spacing: 8) {
      ForEach(buttons) { button in
        Button {
          act(button.action)
        } label: {
          Text(button.title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(button.isMain ? inks.onAccent.color : inks.ink.color)
            .padding(.horizontal, 15)
            .padding(.vertical, 8)
            .background(Capsule().fill(button.isMain ? inks.accent.color : inks.button.color))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
      }
    }
  }
}

/// One part of a widget.
private struct BlockView: View {
  @Environment(\.widgetInks) private var inks
  let block: WidgetCard.Block
  let model: WidgetModel
  let act: (WidgetCard.Button.Action) -> Void
  let refit: () -> Void

  var body: some View {
    switch block {
    case .figure(let value, let words, let symbol):
      HStack(spacing: 14) {
        Text(value)
          .font(.system(size: 38, weight: .semibold)).tracking(-1.1).monospacedDigit()
          .lineLimit(1).minimumScaleFactor(0.5).layoutPriority(1)
        Text(words).foregroundStyle(inks.soft.color).frame(maxWidth: .infinity, alignment: .leading)
        if let symbol { symbol.picture(size: 31, inks) }
      }
      .accessibilityElement(children: .combine)
    case .facts(let facts):
      HStack(alignment: .top, spacing: 14) {
        ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
          VStack(alignment: .leading, spacing: 1) {
            small(fact.name)
            Text(fact.value).fontWeight(.semibold).monospacedDigit()
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .accessibilityElement(children: .combine)
        }
      }
    case .line(let points, let unit): CurveView(points: points, unit: unit)
    case .bars(let points): bars(points)
    case .chances(let points): ChancesView(points: points)
    case .days(let days): self.days(days)
    case .table(let header, let rows): table(header, rows)
    case .items(let items):
      VStack(alignment: .leading, spacing: 6) {
        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
          HStack(alignment: .firstTextBaseline, spacing: 9) {
            Circle().fill(inks.accent.color).frame(width: 5, height: 5).offset(y: -3).accessibilityHidden(true)
            Text(item)
          }
        }
      }
    case .times(let times): self.times(times)
    case .cities(let cities): CitiesView(cities: cities)
    case .exchange(let exchange): ExchangeView(exchange: exchange, model: model)
    case .trip(let trip): TripView(trip: trip, model: model, act: act, refit: refit)
    case .timer(let timer): TimerView(timer: timer)
    case .ticks(let ticks): TicksView(ticks: ticks, model: model)
    case .events(let events): EventsView(events: events)
    case .flight(let flight): FlightView(flight: flight)
    case .fares(let fares): FaresView(fares: fares)
    case .departures(let departures): DeparturesView(departures: departures)
    case .camera(let camera): CameraView(camera: camera, player: model.player)
    case .agents(let agents): AgentsView(agents: agents, model: model, act: act)
    case .asks(let ask): asks(ask)
    case .ideas(let ideas): IdeasView(ideas: ideas, model: model, act: act)
    case .paper(let paper): PaperView(paper: paper, act: act)
    case .watch(let watch): WatchView(watch: watch, model: model, act: act, refit: refit)
    case .words(let words): Text(words).foregroundStyle(inks.soft.color)
    }
  }

  /// An agent's own card fills this one, and draws its buttons.
  private func asks(_ ask: WidgetCard.AgentAsk) -> some View {
    let buttons = model.widget.buttons
    return AgentFaceView(
      title: ask.name, line: ask.line, face: ask.face, asks: true, isNight: model.isNight,
      isContrasty: model.increaseContrast, buttons: buttons.map(\.title)
    ) { act(buttons[$0].action) }
    .padding(.horizontal, -Tokens.Widget.padding.left)
    .padding(.vertical, -Tokens.Widget.padding.top)
  }

  private func small(_ words: String) -> some View {
    Text(words).font(.system(size: 12)).foregroundStyle(inks.faint.color)
  }

  private func bars(_ points: [WidgetCard.Point]) -> some View {
    let most = max(points.map(\.value).max() ?? 1, .leastNonzeroMagnitude)
    return Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 9) {
      ForEach(Array(points.enumerated()), id: \.offset) { _, point in
        GridRow {
          Text(point.label).lineLimit(1).frame(maxWidth: 124, alignment: .leading)
          GeometryReader { room in
            Capsule().fill(inks.accent.color).frame(width: max(4, room.size.width * point.value / most), height: 8)
              .frame(maxHeight: .infinity)
          }
          .frame(height: 15)
          Text(point.words ?? figure(point.value)).monospacedDigit().gridColumnAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
      }
    }
    .font(.system(size: 12.5))
  }

  private func days(_ days: [WidgetCard.Day]) -> some View {
    VStack(spacing: 12) {
      hairline
      HStack(spacing: 6) {
        ForEach(Array(days.enumerated()), id: \.offset) { _, day in
          VStack(spacing: 5) {
            small(day.name)
            day.symbol.picture(size: 17, inks).frame(height: 22)
            HStack(spacing: 4) {
              Text("\(day.high)°").fontWeight(.semibold)
              small("\(day.low)°")
            }
            .monospacedDigit()
          }
          .frame(maxWidth: .infinity)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel("\(day.name), \(day.symbol.rawValue), high \(day.high), low \(day.low)")
        }
      }
    }
  }

  private var hairline: some View { Rectangle().fill(inks.hairline.color).frame(height: 1) }

  private func table(_ header: [String], _ rows: [[String]]) -> some View {
    Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 6) {
      if header.contains(where: { !$0.isEmpty }) {
        GridRow { ForEach(Array(header.enumerated()), id: \.offset) { _, name in small(name) } }
      }
      ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
        hairline.gridCellUnsizedAxes(.horizontal)
        GridRow {
          ForEach(Array(row.enumerated()), id: \.offset) { column, cell in
            Text(cell).fontWeight(column == 0 ? .medium : .regular).monospacedDigit()
              .fixedSize(horizontal: false, vertical: true)
              // The last column takes what is left, so the lines between rows run the card's width.
              .frame(maxWidth: column == row.count - 1 ? .infinity : nil, alignment: .leading)
          }
        }
        .accessibilityElement(children: .combine)
      }
    }
    .font(.system(size: 13))
  }

  private func times(_ times: [WidgetCard.Fact]) -> some View {
    Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 7) {
      ForEach(Array(times.enumerated()), id: \.offset) { _, time in
        GridRow {
          Text(time.name).foregroundStyle(inks.soft.color).monospacedDigit().gridColumnAlignment(.trailing)
            .fixedSize()
          Text(time.value).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
      }
    }
  }
}

/// A number as short as it can be: "828", "6.1".
private func figure(_ value: Double) -> String {
  value.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "en_GB")))
}

/// A curve with each point's value above it.
private struct CurveView: View {
  @Environment(\.widgetInks) private var inks
  let points: [WidgetCard.Point]
  let unit: String

  private static let height: CGFloat = 76
  private static let (top, bottom): (CGFloat, CGFloat) = (24, 56)

  var body: some View {
    GeometryReader { room in
      let spots = Self.spots(points.map(\.value), width: room.size.width)
      Self.curve(spots).stroke(
        inks.accent.color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
      // Labels too close to read are left out, but never the first and last.
      let every = max(1, Int((CGFloat(points.count) * 40 / room.size.width).rounded(.up)))
      ForEach(Array(zip(points, spots).enumerated()), id: \.offset) { index, pair in
        if index % every == 0 || index == points.count - 1 {
          Text(pair.0.words ?? figure(pair.0.value) + unit)
            .font(.system(size: 12, weight: .semibold)).fixedSize().position(x: pair.1.x, y: pair.1.y - 13)
          Text(pair.0.label)
            .font(.system(size: 11)).foregroundStyle(inks.faint.color).fixedSize()
            .position(x: pair.1.x, y: Self.height - 7)
        }
      }
      .monospacedDigit()
    }
    .frame(height: Self.height)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(points.map { "\($0.label) \($0.words ?? figure($0.value) + unit)" }.joined(separator: ", "))
  }

  static func spots(_ values: [Double], width: CGFloat) -> [CGPoint] {
    let (low, high) = (values.min() ?? 0, values.max() ?? 0)
    let inset: CGFloat = 16
    return values.enumerated().map { index, value in
      let along = values.count > 1 ? CGFloat(index) / CGFloat(values.count - 1) : 0.5
      let up = high > low ? (value - low) / (high - low) : 0.5
      return CGPoint(x: inset + along * (width - 2 * inset), y: bottom - up * (bottom - top))
    }
  }

  private static func curve(_ spots: [CGPoint]) -> Path {
    Path { path in
      guard let first = spots.first else { return }
      path.move(to: first)
      for (from, to) in zip(spots, spots.dropFirst()) {
        let middle = (from.x + to.x) / 2
        path.addCurve(
          to: to, control1: CGPoint(x: middle, y: from.y), control2: CGPoint(x: middle, y: to.y))
      }
    }
  }
}

/// Chances of rain as upright bars; the likely ones are bright.
private struct ChancesView: View {
  @Environment(\.widgetInks) private var inks
  let points: [WidgetCard.Point]

  var body: some View {
    HStack(alignment: .bottom, spacing: 12) {
      ForEach(Array(points.enumerated()), id: \.offset) { _, point in
        VStack(spacing: 4) {
          Text("\(Int(point.value))%").font(.system(size: 11.5, weight: .semibold)).fixedSize()
          RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(inks.accent.color.opacity(point.value >= 50 ? 1 : 0.38))
            .frame(height: max(3, point.value * 0.5))
          Text(point.label).font(.system(size: 11)).foregroundStyle(inks.faint.color).fixedSize()
        }
        .frame(maxWidth: .infinity)
      }
    }
    .monospacedDigit()
    .frame(height: 88, alignment: .bottom)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(points.map { "\($0.label) \(Int($0.value)) per cent" }.joined(separator: ", "))
  }
}

/// The time in each city, kept right while it shows.
private struct CitiesView: View {
  @Environment(\.widgetInks) private var inks
  let cities: [WidgetCard.City]

  var body: some View {
    TimelineView(.everyMinute) { context in
      VStack(spacing: 8) {
        ForEach(Array(cities.enumerated()), id: \.offset) { index, city in
          if index > 0 { Rectangle().fill(inks.hairline.color).frame(height: 1) }
          row(city, at: context.date)
        }
      }
    }
  }

  private func row(_ city: WidgetCard.City, at now: Date) -> some View {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = city.zone
    let isDay = (7..<19).contains(calendar.component(.hour, from: now))
    return HStack(spacing: 11) {
      (isDay ? WidgetCard.Symbol.sun : .moon).picture(size: 16, inks).frame(width: 24)
      VStack(alignment: .leading, spacing: 0) {
        Text(city.name)
        Text(WorldTime.weekday(now, in: city.zone))
          .font(.system(size: 12)).foregroundStyle(inks.faint.color)
      }
      Spacer(minLength: 8)
      Text(WorldTime.clock(now, in: city.zone))
        .font(.system(size: 21, weight: .semibold)).monospacedDigit()
    }
    .accessibilityElement(children: .combine)
  }
}

/// An amount in another currency, with a slider that works it out here.
private struct ExchangeView: View {
  @Environment(\.widgetInks) private var inks
  let exchange: WidgetCard.Exchange
  let model: WidgetModel

  var body: some View {
    let amount = model.amount ?? exchange.amount
    let (gives, gets) = (
      WidgetCard.Exchange.words(amount, exchange.from), WidgetCard.Exchange.words(amount * exchange.rate, exchange.to)
    )
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        Text(gets).font(.system(size: 38, weight: .semibold)).tracking(-1.1).lineLimit(1).minimumScaleFactor(0.5)
        Text("for \(gives)").foregroundStyle(inks.soft.color).lineLimit(1)
      }
      .monospacedDigit()
      .accessibilityElement(children: .combine)
      Slider(
        value: Binding(get: { amount }, set: { model.amount = ($0 / exchange.step).rounded() * exchange.step }),
        in: exchange.step...exchange.most
      )
      .controlSize(.small)
      .tint(inks.accent.color)
      .accessibilityLabel("Amount")
      .accessibilityValue("\(gives) is \(gets)")
    }
  }
}
