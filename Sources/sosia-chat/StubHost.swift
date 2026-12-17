import Brain
import CoreGraphics
import Foundation
import ImageIO

/// Two harmless tools for talking to the brain before Eyes and Hands exist.
struct StubHost: ToolHost {
  /// The colour `screenshot` returns, so you can ask the model what it sees.
  let colour: (name: String, red: Double, green: Double, blue: Double) = ("blue", 0.1, 0.2, 0.9)

  var tools: [ToolSpec] {
    [
      ToolSpec(name: "get_time", description: "The current local time."),
      ToolSpec(name: "screenshot", description: "A picture of the user's screen."),
    ]
  }

  func call(_ call: ToolCall) async -> ToolResult {
    switch call.name {
    case "get_time":
      return .text(Date().formatted(date: .omitted, time: .shortened))
    case "screenshot":
      guard let png = Self.solidPNG(red: colour.red, green: colour.green, blue: colour.blue) else {
        return .error("Couldn't make the picture.")
      }
      return ToolResult(content: [.image(png, mimeType: "image/png")])
    default:
      return .error("Unknown tool.")
    }
  }

  func summary(for call: ToolCall) -> String {
    call.name == "screenshot" ? "Looking at the screen" : "Checking the time"
  }

  /// A 64 × 64 PNG of one colour.
  static func solidPNG(red: Double, green: Double, blue: Double) -> Data? {
    let size = 64
    guard
      let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.setFillColor(CGColor(red: red, green: green, blue: blue, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))
    guard let image = context.makeImage() else { return nil }
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
      return nil
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return data as Data
  }
}
