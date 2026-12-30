import CoreGraphics
import Overlay

/// A diagram on a presentation's own board, for a question from the room (plan 113). It is laid out on a canvas with room for
/// any, and shown as big as fits, so its boxes never depend on the screen.
nonisolated enum DiagramShowing {
  static let whereDrawn = "the presentation's board, which everybody sees"
  static let area = CGRect(x: 0, y: 0, width: 8_000, height: 5_000)
  /// Boxes go further apart than on a whiteboard: from a distance the words on an arrow have to be read too.
  static let spread = CGSize(width: 1.42, height: 1.45)

  /// A place on the page that was shown means nothing here.
  static func placed(_ request: DiagramRequest) -> DiagramRequest {
    var request = request
    for index in request.adds.indices {
      if case .at = request.adds[index].place { request.adds[index].place = .anywhere }
    }
    return request
  }

  static func board(_ diagram: DiagramBoard) -> PresentBoard {
    PresentBoard(
      boxes: diagram.boxes.map { box in
        let middle = CGPoint(x: box.centre.x * spread.width, y: box.centre.y * spread.height)
        return .init(
          id: box.name, label: box.label, hue: hue(box.color), shape: shape(box.shape),
          frame: CGRect(
            x: middle.x - box.frame.width / 2, y: middle.y - box.frame.height / 2, width: box.frame.width,
            height: box.frame.height))
      }, links: diagram.links.map { .init(from: $0.from, to: $0.to, label: $0.label) })
  }

  private static func shape(_ shape: BoxShape) -> PresentBoard.Shape {
    switch shape {
    case .box: .box
    case .ellipse: .ellipse
    case .diamond: .diamond
    }
  }

  private static func hue(_ colour: BoxColor) -> PresentBoard.Hue {
    switch colour {
    case .none, .white, .grey: .plain
    case .blue, .cyan: .blue
    case .teal: .teal
    case .green: .green
    case .yellow: .yellow
    case .orange: .orange
    case .red, .pink: .red
    case .violet: .violet
    }
  }
}
