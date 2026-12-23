import SwiftUI
import Widgets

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
  private var colours: (Color, Color) {
    let (yellow, cloud, blue) = (RGBA(0xFFC861).color, RGBA(0xC9D3E6).color, Tokens.Widget.blue.color)
    return switch self {
    case .sun, .star, .idea, .medal: (yellow, yellow)
    case .moon: (RGBA(0xB9C6EE).color, RGBA(0xB9C6EE).color)
    case .partly: (cloud, yellow)
    case .cloud, .fog, .wind: (cloud, cloud)
    case .drizzle, .rain, .snow, .storm: (cloud, blue)
    case .warning: (RGBA(0xFFB86B).color, RGBA(0xFFB86B).color)
    default: (blue, blue)
    }
  }

  func picture(size: CGFloat) -> some View {
    Image(systemName: name)
      .symbolRenderingMode(.palette)
      .foregroundStyle(colours.0, colours.1)
      .font(.system(size: size))
      .accessibilityHidden(true)
  }
}
