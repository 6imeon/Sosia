import CoreGraphics
import Foundation
import ImageIO

/// Where a display is busy with text and pictures, from a screenshot: a grid of 16 pt cells (plan 24;
/// docs/research/screen-notes.md §3.1). A cell is busy when its brightness varies, or when it is plain but clearly
/// not the page's background, such as a flat game board; the background itself, such as a page's margin, is free.
/// Quartz points (y down). It keeps no pixels, only one flag and one brightness per cell.
nonisolated public struct BusyMap: Sendable, Equatable {
  /// A cell's side in points.
  public static let cell: CGFloat = 16
  /// Pixels sampled across each cell.
  static let samples = 4
  /// Over this standard deviation (out of 255), a cell is busy.
  static let threshold = 10.0
  /// Further than this (out of 255) from the page's background, a plain cell is busy too: a flat game board, a
  /// banner or a big button is something to see, not quiet space (found in the owner's check of plan 24).
  static let offBackground = 14
  /// How far either side of a brightness counts as the same, when finding the background.
  static let backgroundSpread = 3

  /// The display's frame, Quartz points.
  public let frame: CGRect
  let columns: Int
  let rows: Int
  /// Busy cells, row by row from the top.
  let busy: [Bool]
  /// Each cell's mean brightness, 0–255.
  let brightness: [UInt8]
  /// Summed busy cells: `sums[(r) * (columns + 1) + c]` counts the cells above row r and left of column c.
  private let sums: [Int]

  init(frame: CGRect, columns: Int, rows: Int, busy: [Bool], brightness: [UInt8]) {
    self.frame = frame
    self.columns = columns
    self.rows = rows
    self.busy = busy
    self.brightness = brightness
    var sums = [Int](repeating: 0, count: (columns + 1) * (rows + 1))
    for row in 0..<rows {
      var line = 0
      for column in 0..<columns {
        line += busy[row * columns + column] ? 1 : 0
        sums[(row + 1) * (columns + 1) + column + 1] = sums[row * (columns + 1) + column + 1] + line
      }
    }
    self.sums = sums
  }

  /// From a screenshot's JPEG and the frame of the display it shows.
  public static func make(jpeg: Data, frame: CGRect) -> BusyMap? {
    guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return nil }
    return make(image: image, frame: frame)
  }

  /// From an image of the display at `frame`, at any scale.
  static func make(image: CGImage, frame: CGRect) -> BusyMap? {
    let columns = Int((frame.width / cell).rounded(.up))
    let rows = Int((frame.height / cell).rounded(.up))
    guard columns > 0, rows > 0 else { return nil }
    let width = columns * samples
    let height = rows * samples
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    else { return nil }
    context.interpolationQuality = .medium
    // The last column and row of cells may hang over the display's edge: the image fills only the display's part.
    let drawn = CGSize(
      width: CGFloat(width) * frame.width / (CGFloat(columns) * cell),
      height: CGFloat(height) * frame.height / (CGFloat(rows) * cell))
    context.draw(image, in: CGRect(x: 0, y: CGFloat(height) - drawn.height, width: drawn.width, height: drawn.height))
    guard let data = context.data else { return nil }
    let pixels = data.bindMemory(to: UInt8.self, capacity: width * height)
    let stride = context.bytesPerRow
    var busy = [Bool](repeating: false, count: columns * rows)
    var brightness = [UInt8](repeating: 0, count: columns * rows)
    let count = Double(samples * samples)
    // A bitmap context's first row in memory is the top of the image.
    for row in 0..<rows {
      for column in 0..<columns {
        var sum = 0.0
        var squares = 0.0
        for y in 0..<samples {
          let line = (row * samples + y) * stride + column * samples
          for x in 0..<samples {
            let value = Double(pixels[line + x])
            sum += value
            squares += value * value
          }
        }
        let mean = sum / count
        let deviation = (max(0, squares / count - mean * mean)).squareRoot()
        busy[row * columns + column] = deviation > threshold
        brightness[row * columns + column] = UInt8(min(255, max(0, mean.rounded())))
      }
    }
    return BusyMap(
      frame: frame, columns: columns, rows: rows, busy: marked(busy, brightness: brightness), brightness: brightness)
  }

  /// `busy` with plain cells far from the background marked busy as well. The background is the brightness most
  /// plain cells share, give or take `backgroundSpread`. With no plain cells, nothing changes.
  static func marked(_ busy: [Bool], brightness: [UInt8]) -> [Bool] {
    var counts = [Int](repeating: 0, count: 256)
    for (index, level) in brightness.enumerated() where !busy[index] { counts[Int(level)] += 1 }
    var background: Int?
    var most = 0
    for level in 0..<256 {
      let near = counts[max(0, level - backgroundSpread)...min(255, level + backgroundSpread)].reduce(0, +)
      if near > most {
        most = near
        background = level
      }
    }
    guard let background else { return busy }
    return busy.indices.map { index in
      busy[index] || abs(Int(brightness[index]) - background) > offBackground
    }
  }

  /// The cells a rect (Quartz) covers, clipped to the grid; nil when it covers none.
  private func cells(of rect: CGRect) -> (columns: Range<Int>, rows: Range<Int>)? {
    let local = rect.offsetBy(dx: -frame.minX, dy: -frame.minY)
    let left = max(0, Int((local.minX / Self.cell).rounded(.down)))
    let right = min(columns, Int((local.maxX / Self.cell).rounded(.up)))
    let top = max(0, Int((local.minY / Self.cell).rounded(.down)))
    let bottom = min(rows, Int((local.maxY / Self.cell).rounded(.up)))
    guard left < right, top < bottom else { return nil }
    return (left..<right, top..<bottom)
  }

  /// The share of the cells under `rect` that are busy, 0–1. Off the display counts as free.
  public func busyShare(of rect: CGRect) -> Double {
    guard let (columns, rows) = cells(of: rect) else { return 0 }
    let width = self.columns + 1
    let total =
      sums[rows.upperBound * width + columns.upperBound] - sums[rows.lowerBound * width + columns.upperBound]
      - sums[rows.upperBound * width + columns.lowerBound] + sums[rows.lowerBound * width + columns.lowerBound]
    return Double(total) / Double(columns.count * rows.count)
  }

  /// The mean brightness under `rect`, 0–1; nil off the display.
  public func brightness(of rect: CGRect) -> Double? {
    guard let (columns, rows) = cells(of: rect) else { return nil }
    var sum = 0
    for row in rows {
      for column in columns { sum += Int(brightness[row * self.columns + column]) }
    }
    return Double(sum) / Double(columns.count * rows.count) / 255
  }
}
