import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import Testing

@testable import Eyes

struct FilmRollTests {
  /// Fifteen a second, a whole one each second.
  private func film(_ roll: inout FilmRoll<Int>, from start: Double = 0, seconds: Double, clearEvery: Double? = 2) {
    for frame in 0..<Int(seconds * 15) {
      let time = start + Double(frame) / 15
      if let clearEvery, frame % Int(clearEvery * 15) == 0 { roll.looked(at: time, isClear: true) }
      roll.add(Int(time * 15 + 0.5), at: time, isWhole: frame % 15 == 0)
    }
  }

  @Test func itNeverHoldsMoreThanItsTime() {
    var roll = FilmRoll<Int>(seconds: 30)
    for minute in 0..<10 {
      film(&roll, from: Double(minute) * 60, seconds: 60)
      #expect(roll.length <= 30 && roll.length > 28)
      #expect(roll.runs.joined().count <= 30 * 15 + 1)
    }
    // The picture stands still, so no frames come: what there is grows old all the same.
    roll.looked(at: 640, isClear: true)
    #expect(roll.runs.isEmpty)
  }

  @Test func nothingIsKeptBeforeItWasFoundClear() {
    var roll = FilmRoll<Int>(seconds: 30)
    film(&roll, seconds: 5, clearEvery: nil)
    #expect(roll.runs.isEmpty)
    // Not from the middle of a run either: that can't be read without its beginning.
    roll.looked(at: 5.5, isClear: true)
    roll.add(1, at: 5.6, isWhole: false)
    #expect(roll.runs.isEmpty)
    roll.add(2, at: 6, isWhole: true)
    #expect(roll.runs.count == 1)
  }

  /// A password field came on show: what was filmed since the last clear look goes, and nothing more is kept.
  @Test func somethingSecretEndsIt() {
    var roll = FilmRoll<Int>(seconds: 30)
    film(&roll, seconds: 9)
    // Clear at 8, and filmed until 9: only up to 8 may be used.
    let clip = roll.clip(from: 4, to: 9)
    #expect(clip.last?.last.map { $0.at <= 8 } == true && clip.first?.first?.at == 4)
    roll.looked(at: 9.5, isClear: false)
    #expect(roll.runs.joined().allSatisfy { $0.at < 8 })
    #expect(roll.clip(from: 0, to: 9).isEmpty)
    roll.add(3, at: 10, isWhole: true)
    #expect(roll.runs.joined().allSatisfy { $0.at < 8 })
    // Clear again: from there on, and not across the gap.
    roll.looked(at: 11, isClear: true)
    roll.add(4, at: 11.5, isWhole: true)
    roll.looked(at: 12, isClear: true)
    #expect(roll.runs.last?.first?.frame == 4)
  }

  /// Two looks can overlap: the older one, clear, says nothing of what the newer one found.
  @Test func anOlderLookChangesNothing() {
    var roll = FilmRoll<Int>(seconds: 30)
    film(&roll, seconds: 5)
    roll.looked(at: 6, isClear: false)
    roll.looked(at: 5.5, isClear: true)
    roll.add(9, at: 6.1, isWhole: true)
    #expect(roll.runs.joined().allSatisfy { $0.at <= 4 })
  }

  /// A run from before a break isn't gone on with after it: the frames between are missing.
  @Test func nothingIsJoinedAcrossABreak() {
    var roll = FilmRoll<Int>(seconds: 30)
    roll.looked(at: 0, isClear: true)
    roll.add(1, at: 0, isWhole: true)
    roll.looked(at: 0.2, isClear: true)
    roll.looked(at: 0.4, isClear: false)
    roll.looked(at: 0.6, isClear: true)
    roll.add(2, at: 0.8, isWhole: false)
    #expect(roll.runs.joined().map(\.frame) == [1])
  }

  @Test func aClipBeginsWithWhatWasOnShow() {
    var roll = FilmRoll<Int>(seconds: 30)
    roll.looked(at: 0, isClear: true)
    roll.add(1, at: 0, isWhole: true)
    roll.add(2, at: 5, isWhole: true)
    roll.looked(at: 6, isClear: true)
    #expect(roll.clip(from: 3, to: 6).flatMap { $0.map(\.frame) } == [1, 2])
  }
}

struct FilmTests {
  private static let size = CGSize(width: 640, height: 400)

  /// A frame that shows its own number: eight bars, dark for 0 and light for 1.
  private static func frame(_ number: Int) throws -> CVPixelBuffer {
    var made: CVPixelBuffer?
    CVPixelBufferCreate(
      nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA,
      [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &made)
    let buffer = try #require(made)
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    let base = try #require(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
    let row = CVPixelBufferGetBytesPerRow(buffer)
    for bar in 0..<8 {
      let grey: Int32 = number >> bar & 1 == 1 ? 230 : 25
      for y in 0..<Int(size.height) { memset(base + y * row + bar * 320, grey, 320) }
    }
    return buffer
  }

  /// The number a picture shows, from the part of it that begins at `origin`, `width` across.
  private static func number(in image: CGImage, at origin: CGPoint = .zero, width: CGFloat) throws -> Int {
    var number = 0
    for bit in 0..<8 {
      let point = CGPoint(x: origin.x + (CGFloat(bit) + 0.5) * width / 8, y: origin.y + width * 0.5)
      let dot = try #require(image.cropping(to: CGRect(x: point.x, y: point.y, width: 1, height: 1)))
      var pixel = [UInt8](repeating: 0, count: 4)
      let context = CGContext(
        data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      context?.draw(dot, in: CGRect(x: 0, y: 0, width: 1, height: 1))
      if pixel[0] > 128 { number |= 1 << bit }
    }
    return number
  }

  private static func packer(frames: Int, keeps seconds: Double = 30) throws -> FilmPacker {
    let packer = try #require(FilmPacker(size: size, perSecond: 15, bits: 4_000_000, keeps: seconds))
    packer.roll.withLock { $0.looked(at: 100, isClear: true) }
    for number in 0..<frames {
      packer.add(try frame(number), at: CMTime(value: CMTimeValue(1_500 + number), timescale: 15))
    }
    packer.settle()
    packer.roll.withLock { $0.looked(at: 100 + Double(frames) / 15, isClear: true) }
    return packer
  }

  /// Packed and unpacked again, the strip has the right moments, in order.
  @Test func theStripHasTheRightFrames() async throws {
    let packer = try Self.packer(frames: 90)
    defer { packer.end() }
    let clip = try #require(packer.clip(from: 102.01, to: 104.81))
    let stills = await clip.stills(FilmStrip.times(from: 102.01, to: 104.81))
    let numbers = try stills.map { try Self.number(in: $0.image, width: 640) }
    #expect(numbers == [30, 36, 42, 48, 54, 60, 66, 72])
    let strip = try #require(FilmStrip.draw(stills, zero: 104))
    #expect(strip.width == 640 * 4 + 12 && strip.height == 804)
    // The second in the lower row is the sixth.
    #expect(try Self.number(in: strip, at: CGPoint(x: 644, y: 404 - 100), width: 640) == 60)
  }

  @Test func afterTheEndNothingIsLeft() throws {
    let packer = try Self.packer(frames: 30)
    packer.end()
    #expect(packer.roll.withLock { $0.runs.isEmpty } && packer.clip(from: 100, to: 102) == nil)
    packer.add(try Self.frame(1), at: CMTime(value: 1_600, timescale: 15))
    #expect(packer.roll.withLock { $0.runs.isEmpty })
  }

  @Test func timesAreCountedFromTheirWords() {
    #expect(FilmStrip.label(98.6, from: 100) == "−1.4 s")
    #expect(FilmStrip.label(100.01, from: 100) == "0.0 s" && FilmStrip.label(102, from: 100) == "+2.0 s")
    #expect(FilmStrip.times(from: 0, to: 7) == [0, 1, 2, 3, 4, 5, 6, 7])
  }

  @Test func onePictureIsNoMovement() throws {
    let image = try #require(ImageEncoder.image(try Self.frame(3)))
    #expect(FilmStrip.draw([.init(image: image, at: 1)], zero: 1) == nil)
  }

  /// Closer is the same dots, not fewer: half the window each way, never past its edge.
  @Test func closerIsWholeInsideThePicture() throws {
    let image = try #require(ImageEncoder.image(try Self.frame(3)))
    let part = try #require(FilmStrip.closer(image, round: CGPoint(x: 1, y: 0)))
    #expect(part.width == 320 && part.height == 200)
  }

  @Test func filmIsEvenAndNoWiderThanItNeedsToBe() {
    #expect(WindowReel.size(of: CGSize(width: 1_440, height: 900), scale: 2) == CGSize(width: 1_280, height: 800))
    let small = WindowReel.size(of: CGSize(width: 501, height: 333), scale: 1)
    #expect(small == CGSize(width: 500, height: 332))
  }

  /// A real window, on the screen: `SOSIA_SHOOT=<pid>` of SosiaFixture, whose window must be moving.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_FILM"] != nil))
  func aRealWindow() async throws {
    let pid = try #require(ProcessInfo.processInfo.environment["SOSIA_FILM"].flatMap { pid_t($0) })
    let window = try #require(WindowCamera.window(of: pid))
    let reel = WindowReel()
    #expect(await reel.film(window.id, CGRect(origin: .zero, size: window.frame.size), perSecond: 15))
    for _ in 0..<20 {
      await reel.looked(at: FilmClock.now, isClear: true)
      try await Task.sleep(for: .seconds(2))
    }
    let now = FilmClock.now
    await reel.looked(at: now, isClear: true)
    let held = await reel.held
    let before = ContinuousClock.now
    let clip = try #require(await reel.clip(from: now - 4, to: now))
    let stills = await clip.stills(FilmStrip.times(from: now - 4, to: now))
    print(
      "held \(held.seconds) s, \(held.bytes / 1_000_000) MB; \(stills.count) stills in \(ContinuousClock.now - before)")
    #expect(held.seconds <= 30 && stills.count == 8)
    if let out = ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"],
      let strip = FilmStrip.draw(stills, zero: now), let jpeg = ImageEncoder.jpeg(strip)
    {
      try jpeg.write(to: URL(filePath: out).appending(path: "strip.jpg"))
    }
    // Slower, as on a hot Mac: what was filmed stays.
    #expect(await reel.film(window.id, CGRect(origin: .zero, size: window.frame.size), perSecond: 4))
    #expect(await reel.held.seconds > 25)
    await reel.stop()
    #expect(await reel.held.bytes == 0)
  }
}
