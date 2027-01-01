import CoreGraphics
import CoreVideo
import Foundation

/// The screen in square tiles, each with a fingerprint of its pixels, so Sosia can tell which part of a frame changed
/// (plan 65). ScreenCaptureKit's own list of what changed names whole windows, which is too coarse: a spinner in one
/// window marks everything the window covers.
struct ScreenTiles: Sendable, Equatable {
  /// A tile's side, in frame pixels.
  static let side = 32

  let columns: Int
  let rows: Int
  private(set) var prints: [UInt64]
  /// When each tile last changed.
  private(set) var changed: [ContinuousClock.Instant]
  /// When the run of changes that one ended began: changes no further apart than `pause`.
  private var began: [ContinuousClock.Instant]

  /// The longest gap inside one run of changes.
  static let pause: Duration = .milliseconds(400)
  /// A run this long is something that moves by itself, such as a spinner or a video, and not a step's doing.
  static let restlessAfter: Duration = .milliseconds(1500)

  /// The first frame: nothing says what it replaced, so every tile counts as changed then.
  init(columns: Int, rows: Int, prints: [UInt64], at time: ContinuousClock.Instant) {
    self.columns = columns
    self.rows = rows
    self.prints = prints
    changed = Array(repeating: time, count: prints.count)
    began = changed
  }

  /// Takes the next frame's fingerprints. A frame of another size starts again.
  mutating func take(columns: Int, rows: Int, prints new: [UInt64], at time: ContinuousClock.Instant) {
    guard columns == self.columns, rows == self.rows, new.count == prints.count else {
      self = ScreenTiles(columns: columns, rows: rows, prints: new, at: time)
      return
    }
    for index in new.indices where new[index] != prints[index] {
      if time - changed[index] > Self.pause { began[index] = time }
      changed[index] = time
    }
    prints = new
  }

  /// The latest change among `tiles`.
  func lastChange(in tiles: Set<Int>) -> ContinuousClock.Instant? {
    tiles.lazy.filter(changed.indices.contains).map { changed[$0] }.max()
  }

  /// The latest change anywhere.
  var lastChange: ContinuousClock.Instant? { changed.max() }

  /// The tiles that were moving by themselves at `time`.
  func restless(at time: ContinuousClock.Instant) -> Set<Int> {
    Set(
      changed.indices.filter { time - changed[$0] <= Self.pause && changed[$0] - began[$0] >= Self.restlessAfter })
  }

  /// A 32-bit frame's fingerprints, from every second row: enough to catch a caret, at half the reading.
  static func prints(of buffer: CVPixelBuffer) -> (columns: Int, rows: Int, prints: [UInt64])? {
    guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
    let (width, height) = (CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer))
    let bytes = UnsafeRawBufferPointer(start: base, count: CVPixelBufferGetBytesPerRow(buffer) * height)
    return prints(of: bytes, width: width, height: height, rowBytes: CVPixelBufferGetBytesPerRow(buffer))
  }

  static func prints(
    of bytes: UnsafeRawBufferPointer, width: Int, height: Int, rowBytes: Int
  ) -> (columns: Int, rows: Int, prints: [UInt64])? {
    guard width > 0, height > 0, rowBytes >= width * 4, bytes.count >= rowBytes * height else { return nil }
    let (columns, rows) = ((width + side - 1) / side, (height + side - 1) / side)
    var prints = [UInt64](repeating: 0xcbf2_9ce4_8422_2325, count: columns * rows)
    prints.withUnsafeMutableBufferPointer { prints in
      for y in stride(from: 0, to: height, by: 2) {
        let (row, line) = (y / side * columns, y * rowBytes)
        for column in 0..<columns {
          let (start, end) = (column * side, min(width, (column + 1) * side))
          var print = prints[row + column]
          var x = start
          // Two pixels at a time, then a last odd one.
          while x + 2 <= end {
            print = (print ^ bytes.loadUnaligned(fromByteOffset: line + x * 4, as: UInt64.self)) &* 0x100_0000_01b3
            print ^= print >> 29
            x += 2
          }
          if x < end {
            let last = UInt64(bytes.loadUnaligned(fromByteOffset: line + x * 4, as: UInt32.self))
            print = (print ^ last) &* 0x100_0000_01b3
          }
          prints[row + column] = print
        }
      }
    }
    return (columns, rows, prints)
  }
}

/// A window as the window server lists it: where it is and whose. Never its title.
public struct ListedWindow: Sendable, Equatable {
  var id: CGWindowID
  public var pid: pid_t
  /// Quartz points.
  public var frame: CGRect
  /// 0 for an app's ordinary windows; menus, the menu bar and the Dock are higher.
  public var layer = 0

  /// The windows on screen now, front to back, without the pointer and any that can't be seen, and
  /// without Sosia's own unless asked for.
  public static func onScreen(withOwn: Bool = false) -> [ListedWindow] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
    return read(list as? [[String: Any]] ?? [], own: withOwn ? nil : ProcessInfo.processInfo.processIdentifier)
  }

  static func read(_ list: [[String: Any]], own: pid_t?) -> [ListedWindow] {
    let pointerLayer = Int(CGWindowLevelForKey(.cursorWindow))
    return list.compactMap { window in
      guard let pid = window[kCGWindowOwnerPID as String] as? Int32, pid != own,
        let id = window[kCGWindowNumber as String] as? UInt32,
        let layer = window[kCGWindowLayer as String] as? Int, layer >= 0, layer < pointerLayer,
        (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
        let bounds = window[kCGWindowBounds as String] as? NSDictionary,
        let frame = CGRect(dictionaryRepresentation: bounds)
      else { return nil }
      return ListedWindow(id: id, pid: pid, frame: frame, layer: layer)
    }
  }
}

/// The screen just before a step, to tell the step's result from what was there or moving already (plan 65).
public struct ScreenBefore: Sendable {
  let windows: [ListedWindow]
  /// The app in front.
  public let front: pid_t?
  /// Tiles that were moving by themselves, in the stream's grid as it was then.
  let restless: Set<Int>
  let generation: Int

  init(windows: [ListedWindow], restless: Set<Int> = [], generation: Int = 0) {
    self.windows = windows
    front = Self.front(windows)
    self.restless = restless
    self.generation = generation
  }

  static func front(_ windows: [ListedWindow]) -> pid_t? { windows.first { $0.layer == 0 }?.pid }
}

/// The part of the screen a step's result shows in (plan 65): where its app is on top or was, wherever another window
/// is on top than before the step, and the app that came to the front, such as the browser after a click on a link.
struct SettleArea: Sendable {
  let pid: pid_t
  let before: ScreenBefore

  private static let spots = [
    CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.02, y: 0.02), CGPoint(x: 0.98, y: 0.02), CGPoint(x: 0.02, y: 0.98),
    CGPoint(x: 0.98, y: 0.98),
  ]

  /// The tiles to watch, of a grid over the display whose Quartz frame is `display`, drawn at `scale` frame pixels a
  /// point. A tile on the edge of two windows is watched if either says so. Empty when the app shows nowhere on it.
  func tiles(_ windows: [ListedWindow], columns: Int, rows: Int, display: CGRect, scale: Double) -> Set<Int> {
    guard scale > 0 else { return [] }
    let side = Double(ScreenTiles.side) / scale
    let front = ScreenBefore.front(windows)
    let came = front == before.front ? nil : front
    var tiles: Set<Int> = []
    for row in 0..<rows {
      for column in 0..<columns {
        let mine = Self.spots.contains { spot in
          // The last row and column can reach past the display.
          let point = CGPoint(
            x: min(display.minX + (Double(column) + spot.x) * side, display.maxX - 1),
            y: min(display.minY + (Double(row) + spot.y) * side, display.maxY - 1))
          let top = windows.first { $0.frame.contains(point) }
          let was = before.windows.first { $0.frame.contains(point) }
          return top?.id != was?.id || top.map { $0.pid == pid || $0.pid == came } ?? false
        }
        if mine { tiles.insert(row * columns + column) }
      }
    }
    return tiles
  }
}
