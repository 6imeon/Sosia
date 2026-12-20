// Draws one of bench2.py's canned windows as a picture, so the canned screenshot shows what the canned snapshot
// says: each element's label (and value) at its frame, buttons boxed, on a 1512x982 screen. Reads the snapshot
// text on stdin and writes a PNG to the path given as the only argument. Nothing on the Mac is read.
//
//   swift scripts/measure/brain/bench2_screen.swift out.png < snapshot.txt
import AppKit

guard CommandLine.arguments.count == 2 else {
  FileHandle.standardError.write("usage: bench2_screen.swift out.png < snapshot.txt\n".data(using: .utf8) ?? Data())
  exit(2)
}
let lines = (readLine(strippingNewline: true).map { [$0] } ?? []) + Array(sequence(state: ()) { _ in readLine() })
let width = 1512, height = 982
guard
  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
  let base = NSGraphicsContext(bitmapImageRep: rep)
else { exit(1) }
// Flip so y grows downwards, as snapshot frames do, and tell AppKit so text stays upright.
base.cgContext.translateBy(x: 0, y: CGFloat(height))
base.cgContext.scaleBy(x: 1, y: -1)
NSGraphicsContext.current = NSGraphicsContext(cgContext: base.cgContext, flipped: true)
NSColor(white: 0.93, alpha: 1).setFill()
NSRect(x: 0, y: 0, width: width, height: height).fill()

let pattern = try NSRegularExpression(
  pattern: #"^\s*e\d+ (\S+)(?: "((?:[^"\\]|\\.)*)")?(?: =("(?:[^"\\]|\\.)*"|\S+))?.*?\[(-?\d+),(-?\d+),(\d+),(\d+)\]"#)
for line in lines {
  let ns = line as NSString
  guard let m = pattern.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
  func group(_ i: Int) -> String? {
    m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i))
  }
  let role = group(1) ?? ""
  let label = (group(2) ?? "").replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\n", with: " ")
  var value = (group(3) ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "\""))
  value = value.replacingOccurrences(of: "\\n", with: " ")
  let x = Double(group(4) ?? "0") ?? 0, y = Double(group(5) ?? "0") ?? 0
  let w = Double(group(6) ?? "0") ?? 0, h = Double(group(7) ?? "0") ?? 0
  let rect = NSRect(x: x, y: y, width: w, height: h)
  switch role {
  case "window":
    NSColor.white.setFill()
    rect.fill()
    NSColor(white: 0.85, alpha: 1).setFill()
    NSRect(x: x, y: y, width: w, height: 28).fill()
  case "button", "radio", "textfield", "textfield/search", "textarea":
    NSColor(white: 0.6, alpha: 1).setStroke()
    NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4).stroke()
  case "row":
    if line.hasSuffix("selected") {
      NSColor(calibratedRed: 0.75, green: 0.85, blue: 1, alpha: 1).setFill()
      rect.fill()
    }
  default: break
  }
  if ["outline", "toolbar", "radiogroup", "table", "group"].contains(role) { continue }
  let words = role == "window" ? label : [label, value].filter { !$0.isEmpty }.joined(separator: "  ")
  guard !words.isEmpty else { continue }
  let size: CGFloat = role == "button" || role == "radio" ? 9 : 13
  let attributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: size), .foregroundColor: NSColor.black,
  ]
  let text = NSAttributedString(string: words, attributes: attributes)
  let box = role == "window" ? NSRect(x: x + 8, y: y + 6, width: w - 16, height: 20) : rect.insetBy(dx: 3, dy: 2)
  text.draw(with: box, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
}
NSGraphicsContext.current = nil
guard let data = rep.representation(using: .png, properties: [:]) else { exit(1) }
try data.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
