import CoreGraphics
import Foundation
import ImageIO
import Synchronization
import UniformTypeIdentifiers

/// The check before a model is added (plan 51): it must call a tool and see the picture the tool gives. Sosia is no
/// use with one that can't. The picture is made up; nothing of the owner's is sent.
public enum ModelCheck {
  public enum Outcome: Sendable, Equatable {
    case works(PicturePlace)
    case noTools
    case noPictures
    /// It couldn't be asked, in words.
    case failed(String)
  }

  /// How long a model has: one on this Mac may first have to be loaded.
  static let limit: Duration = .seconds(AddedConnection.localPatience)

  /// The models an address offers, before it is added.
  public static func models(at address: URL, key: String?) async throws -> [ModelInfo] {
    try await ChatModels.fetch(address, key: key ?? "", get: ChatModels.live)
  }

  public static func run(_ added: AddedModel, key: String?) async -> Outcome {
    var configuration = ChatMessages.Configuration(name: added.name, model: added.model)
    configuration.isCheck = true
    configuration.retryDelays = [.seconds(1)]
    let checked = configuration
    return await run { place, host in
      var configuration = checked
      configuration.pictures = place
      return AddedConnection.brain(configuration, for: added, system: system, host: host, key: { key })
    }
  }

  static let question =
    "Look at the picture. It has three stripes. Say their colours from left to right, in three words."

  static let system =
    "You check pictures. Use the look tool when you are asked what you see, then answer in a few words."

  /// Tries each place a picture can go. The first that works is kept with the model.
  static func run(_ make: (PicturePlace, any ToolHost) -> any Brain) async -> Outcome {
    var blind = Outcome.noPictures
    for place in [PicturePlace.after, .inResult] {
      let host = Host()
      let brain = make(place, host)
      let (words, end) = await ask(brain)
      await brain.shutdown()
      if Task.isCancelled { return .failed("The check was stopped.") }
      if end == .interrupted { return .failed("It took too long to answer.") }
      let said = ChatWords(name: brain.maker, isCheck: true)
      guard host.looked else {
        guard case .failed(let why) = end else { return .noTools }
        // A server says no to a tool as it does to anything else it can't take.
        return .failed([said.notTaken, said.noSuchModel].contains(why) ? "\(why) Or the model can't use tools." : why)
      }
      if host.isSeen(in: words) { return .works(place) }
      // Said only if the other place fails too: a server that refuses the picture here may take it there.
      guard case .failed(let why) = end else { continue }
      blind = .failed(
        [said.notTaken, said.noSuchModel].contains(why)
          ? "\(said.name) didn't accept the test picture, so this model may not see your screen." : why)
    }
    return blind
  }

  private static func ask(_ brain: any Brain) async -> (words: String, end: TurnEnd?) {
    let late = Task {
      try await Task.sleep(for: limit)
      await brain.interrupt()
    }
    defer { late.cancel() }
    var words = ""
    var end: TurnEnd?
    for await event in brain.send(TurnInput(text: question)) {
      switch event {
      case .words(let more): words += more
      case .done(let how): end = how
      default: break
      }
    }
    return (words, end)
  }

  /// One tool, which gives a picture of three stripes. Their colours are picked by chance out of sixty ways, so that a
  /// guess is seldom right.
  final class Host: ToolHost {
    struct Colour: Sendable {
      var name: String
      var parts: [CGFloat]
    }

    static let colours = [
      Colour(name: "red", parts: [1, 0, 0, 1]), Colour(name: "green", parts: [0, 0.6, 0, 1]),
      Colour(name: "blue", parts: [0, 0, 1, 1]), Colour(name: "yellow", parts: [1, 0.9, 0, 1]),
      Colour(name: "black", parts: [0, 0, 0, 1]),
    ]

    let stripes = Array(colours.shuffled().prefix(3))
    private let calls = Mutex(0)
    var looked: Bool { calls.withLock { $0 > 0 } }

    /// The answer names these colours in this order, and no other.
    func isSeen(in answer: String) -> Bool {
      let names = Set(Self.colours.map(\.name))
      let said = answer.lowercased().split { !$0.isLetter }.map(String.init).filter(names.contains)
      return said == stripes.map(\.name)
    }

    var tools: [ToolSpec] {
      [
        ToolSpec(
          name: "look", description: "Gives a picture of what is in front of you.",
          inputSchema: ["type": "object", "properties": [:]])
      ]
    }

    func call(_ call: ToolCall) async -> ToolResult {
      calls.withLock { $0 += 1 }
      guard let picture = Self.picture(stripes) else { return .error("There is no picture.") }
      return ToolResult(content: [.image(picture, mimeType: "image/png")])
    }

    func summary(for call: ToolCall) -> String { "Looking" }

    static func picture(_ stripes: [Colour]) -> Data? {
      let (stripe, height) = (120, 240)
      let data = NSMutableData()
      guard let space = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
          data: nil, width: stripe * stripes.count, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      else { return nil }
      for (place, colour) in stripes.enumerated() {
        guard let fill = CGColor(colorSpace: space, components: colour.parts) else { return nil }
        context.setFillColor(fill)
        context.fill(CGRect(x: place * stripe, y: 0, width: stripe, height: height))
      }
      guard let image = context.makeImage(),
        let writer = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
      else { return nil }
      CGImageDestinationAddImage(writer, image, nil)
      return CGImageDestinationFinalize(writer) ? data as Data : nil
    }
  }
}
