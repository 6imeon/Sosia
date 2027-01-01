import CoreGraphics
import Foundation
import Hands
import Safety

/// Drawing in Excalidraw (research live-diagrams.md §2, read from its source at commit 9743fa54). Each new box is
/// pasted on its own as its element skeleton JSON, which it labels itself, centred at the pointer; each arrow is
/// then dragged with its arrow tool from box to box, as a person draws one (plan 39). Changes edit a box in place,
/// so its arrows stay joined.
nonisolated struct ExcalidrawDriver: WhiteboardDriver {
  let name = "Excalidraw"
  let insets = CanvasInsets.standard
  var zoom: CGFloat?
  /// Two ways its source says will work, but which have not been tried in the real app, so both are off (plan 122, "To
  /// try by hand"). Growing: the pointer moves to the next box's place rather than clicking there and pressing Esc, and an
  /// arrow is dragged in 6 moves rather than 15. Words: those of an arrow that runs under another box are dragged along
  /// it to the clear.
  static let growsQuicker = false
  static let slidesWords = false
  var growsQuicker = Self.growsQuicker
  var slidesWords = Self.slidesWords
  /// A box at a time, so the diagram grows as the user watches (plan 39). Zoomed far in or out it is one paste: an arrow
  /// drawn by hand there would be a hair or a bar, and only a pasted one can be sized (plan 100).
  var drawsOneAtATime: Bool { (0.5...2).contains(zoom ?? 1) }

  /// In a wide window a panel of colours opens down the left as soon as a tool is picked or a box selected, and an arrow
  /// begun on a box under it is lost (docs/research/lighter-and-quicker.md). So no new box goes there.
  func roomForBoxes(in canvas: CGRect) -> CGRect {
    var insets = insets
    if canvas.width > Self.compactWidth { insets.left = Self.panelWidth }
    return Whiteboards.drawable(canvas, insets)
  }

  /// At 1,000 points wide the panel is a narrow strip, which the usual margin clears.
  private static let compactWidth: CGFloat = 1_000
  private static let panelWidth: CGFloat = 230

  /// An empty Excalidraw has a menu in its middle ("Open", "Help", "Live collaboration"): a click there would press it,
  /// and a paste over it is ignored. It goes when any other tool is picked, and the paste puts the pointer tool back
  /// (plan 97).
  func opening(at spot: CGPoint) -> [Gesture] {
    [.click(spot), .keys([Whiteboards.escape]), .keys([KeyChord("h")])]
  }

  func add(_ boxes: [DiagramBox], links: [DiagramLink]) -> [Gesture] {
    guard !boxes.isEmpty else { return [] }
    let group = boxes.bounds
    let centre = CGPoint(x: group.midX, y: group.midY)
    // The click puts the focus and the pointer on the canvas, as a paste needs; Esc leaves any text editor the
    // click opened. The pasted group comes selected, and the last Esc lets it go.
    return [
      .click(centre), .keys([Whiteboards.escape]), .paste(Self.skeleton(boxes, links: links, zoom: zoom ?? 1)),
      .keys([Whiteboards.escape]),
    ]
  }

  /// Excalidraw's own size for them.
  let arrowWords: CGFloat = 20

  func link(_ link: DiagramLink, from: DiagramBox, to: DiagramBox, spot: CGPoint) -> [Gesture] {
    // The arrow tool binds to both boxes. Dragged from just outside one to just outside the other it keeps to their edges;
    // from middle to middle it would stay there, over the words. Without the zoom only the middles are sure.
    let ends = zoom.map { (from.edge(towards: to.centre, zoom: $0), to.edge(towards: from.centre, zoom: $0)) }
    let (start, end) = ends ?? (from.centre, to.centre)
    var gestures: [Gesture] = [.keys([KeyChord("a")]), .drag(from: start, to: end)]
    if let label = link.label {
      // Anywhere on the arrow will do: its words go on its middle. Over another box, that box might take them (plan 122).
      gestures += [.click(spot, count: 2), .pause(Whiteboards.openDelay), .type(label), .keys([Whiteboards.escape])]
      let middle = from.halfway(to: to)
      if slidesWords, hypot(spot.x - middle.x, spot.y - middle.y) > 1 { gestures.append(.drag(from: middle, to: spot)) }
    }
    return gestures + [.keys([Whiteboards.escape])]
  }

  func paced(_ gestures: [Gesture], isFirst: Bool) -> [Gesture] {
    guard growsQuicker else { return gestures }
    var quick = gestures.map { gesture -> Gesture in
      if case .drag(let from, let to, _) = gesture {
        .drag(from: from, to: to, steps: Self.quickSteps)
      } else {
        gesture
      }
    }
    // The canvas has the focus from the press before, so only the pointer is needed there, as for a picture's parts.
    if !isFirst, quick.count > 2, case .click(let place, 1) = quick[0], quick[1] == .keys([Whiteboards.escape]),
      case .paste = quick[2]
    {
      quick.replaceSubrange(0..<2, with: [.move(place)])
    }
    return quick
  }

  private static let quickSteps = 6

  func recolour(_ box: DiagramBox, to color: BoxColor) -> [Gesture] {
    // G opens the background picker for the selection; the picker's key picks the colour in the light shade.
    [
      .click(box.centre), .keys([KeyChord("g")]), .pause(Whiteboards.openDelay),
      .keys([KeyChord(Self.pickerKey(color))]),
      .keys([Whiteboards.escape]), .keys([Whiteboards.escape]),
    ]
  }

  func relabel(_ box: DiagramBox, to label: String) -> [Gesture] {
    [
      .click(box.centre, count: 2), .pause(Whiteboards.openDelay), .keys([Whiteboards.selectAll]), .type(label),
      .keys([Whiteboards.escape]), .keys([Whiteboards.escape]),
    ]
  }

  func remove(_ box: DiagramBox) -> [Gesture] {
    [.click(box.centre), .keys([Whiteboards.delete])]
  }

  func removeLink(at middle: CGPoint) -> [Gesture] {
    [.click(middle), .keys([Whiteboards.delete])]
  }

  // MARK: - The skeleton

  /// The paste: `excalidraw-api/clipboard` JSON, which Excalidraw reads from plain text (`clipboard.ts`). Positions
  /// are relative to the group; Excalidraw puts the group's centre at the pointer. Everything is sized for `zoom`.
  static func skeleton(_ boxes: [DiagramBox], links: [DiagramLink], zoom: CGFloat = 1) -> String {
    let origin = boxes.bounds.origin
    let size = { (points: CGFloat) in (points / zoom).rounded() }
    let words = { (text: String) -> [String: Any] in zoom == 1 ? ["text": text] : ["text": text, "fontSize": size(20)] }
    var elements: [[String: Any]] = boxes.map { box in
      var element: [String: Any] = [
        "type": shapeType(box.shape), "id": Whiteboards.elementID(box.name),
        "x": size(box.frame.minX - origin.x), "y": size(box.frame.minY - origin.y),
        "width": size(box.frame.width), "height": size(box.frame.height),
        "backgroundColor": fill(box.color), "fillStyle": "solid", "label": words(box.label),
      ]
      if zoom != 1 { element["strokeWidth"] = 2 / zoom }
      if box.shape == .box { element["roundness"] = ["type": 3] }
      return element
    }
    let centres = Dictionary(uniqueKeysWithValues: boxes.map { ($0.name, $0.centre) })
    var board = DiagramBoard()
    boxes.forEach { board.add($0) }
    links.forEach { board.add($0) }
    for link in links {
      guard let from = centres[link.from], let to = centres[link.to] else { continue }
      var arrow: [String: Any] = [
        "type": "arrow", "x": size(from.x - origin.x), "y": size(from.y - origin.y),
        "points": [[0, 0], [size(to.x - from.x), size(to.y - from.y)]],
        "start": ["id": Whiteboards.elementID(link.from)], "end": ["id": Whiteboards.elementID(link.to)],
      ]
      if zoom != 1 { arrow["strokeWidth"] = 2 / zoom }
      if let label = link.label {
        var label = words(label)
        // Off any box the arrow runs under. An older Excalidraw keeps them in the middle.
        if let share = board.clearShare(of: link), share != 0.5 {
          label["labelPosition"] = (share * 100).rounded() / 100
        }
        arrow["label"] = label
      }
      elements.append(arrow)
    }
    let scene: [String: Any] = ["type": "excalidraw-api/clipboard", "elements": elements]
    // Only strings, numbers, arrays and dictionaries go in, so this can't fail.
    guard let data = try? JSONSerialization.data(withJSONObject: scene, options: [.sortedKeys]) else { return "" }
    return String(decoding: data, as: UTF8.self)
  }

  static func shapeType(_ shape: BoxShape) -> String {
    switch shape {
    case .box: "rectangle"
    case .ellipse: "ellipse"
    case .diamond: "diamond"
    }
  }

  /// Excalidraw's palette in the light shade its background picker starts on (`colors.ts`, shade 1).
  static func fill(_ color: BoxColor) -> String {
    switch color {
    case .none: "transparent"
    case .white: "#ffffff"
    case .grey: "#e9ecef"
    case .yellow: "#ffec99"
    case .orange: "#ffd8a8"
    case .red: "#ffc9c9"
    case .pink: "#fcc2d7"
    case .violet: "#d0bfff"
    case .blue: "#a5d8ff"
    case .cyan: "#99e9f2"
    case .teal: "#96f2d7"
    case .green: "#b2f2bb"
    }
  }

  /// The background picker's key for each colour: its palette in order on q w e r t / a s d f g / z x c v b
  /// (`colorPickerUtils.ts`): none, white, grey, black, bronze, cyan, blue, violet, grape, pink, green, teal,
  /// yellow, orange, red.
  static func pickerKey(_ color: BoxColor) -> String {
    switch color {
    case .none: "q"
    case .white: "w"
    case .grey: "e"
    case .cyan: "a"
    case .blue: "s"
    case .violet: "d"
    case .pink: "g"
    case .green: "z"
    case .teal: "x"
    case .yellow: "c"
    case .orange: "v"
    case .red: "b"
    }
  }
}
