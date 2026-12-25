import SwiftUI
import WidgetFacts

extension WidgetCard.Symbol {
  /// The SF Symbol that draws it.
  var name: String {
    switch self {
    case .sun: "sun.max.fill"
    case .moon: "moon.fill"
    case .partly: "cloud.sun.fill"
    case .cloud: "cloud.fill"
    case .fog: "cloud.fog.fill"
    case .drizzle: "cloud.drizzle.fill"
    case .rain: "cloud.rain.fill"
    case .snow: "cloud.snow.fill"
    case .storm: "cloud.bolt.rain.fill"
    case .wind: "wind"
    case .star: "star.fill"
    case .clock: "clock"
    case .run: "figure.run"
    case .money: "banknote"
    case .book: "book.fill"
    case .food: "fork.knife"
    case .plane: "airplane"
    case .train: "tram.fill"
    case .car: "car.fill"
    case .bike: "bicycle"
    case .walk: "figure.walk"
    case .heart: "heart.fill"
    case .check: "checkmark.circle.fill"
    case .warning: "exclamationmark.triangle.fill"
    case .idea: "lightbulb.fill"
    case .music: "music.note"
    case .home: "house.fill"
    case .people: "person.2.fill"
    case .calendar: "calendar"
    case .map: "map.fill"
    case .phone: "iphone"
    case .computer: "laptopcomputer"
    case .medal: "medal.fill"
    case .leaf: "leaf.fill"
    case .flag: "flag.fill"
    }
  }

  /// Its colours, front to back.
  private func colours(_ inks: WidgetInks) -> (Color, Color) {
    let (yellow, cloud, blue) = (inks.sun.color, inks.cloud.color, inks.mark.color)
    return switch self {
    case .sun, .star, .idea, .medal: (yellow, yellow)
    case .moon: (inks.moon.color, inks.moon.color)
    case .partly: (cloud, yellow)
    case .cloud, .fog, .wind: (cloud, cloud)
    case .drizzle, .rain, .snow, .storm: (cloud, blue)
    case .warning: (inks.amber.color, inks.amber.color)
    default: (blue, blue)
    }
  }

  func picture(size: CGFloat, _ inks: WidgetInks) -> some View {
    let colours = colours(inks)
    return Image(systemName: name)
      .symbolRenderingMode(.palette)
      .foregroundStyle(colours.0, colours.1)
      // A white cloud on a pale sky needs an edge.
      .shadow(color: inks == .sky ? inks.ink.opacity(0.45).color : .clear, radius: 1, y: 0.5)
      .font(.system(size: size))
      .accessibilityHidden(true)
  }
}
