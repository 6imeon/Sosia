import AppKit
import SwiftUI
import Testing

@testable import Overlay

/// What the room sees while Sosia presents (plan 111).
@Suite struct PresentPanelTests {
  @MainActor @Test func othersSeeTheSurroundAndNeverTheButtons() {
    let screen = CGRect(x: 0, y: 0, width: 800, height: 500)
    let panel = PresentPanel(PresentModel(.title("Tide", nil), size: screen.size, motion: false), on: screen)
    #expect(panel.sharingType == .readOnly && panel.ignoresMouseEvents && !panel.canBecomeKey)
    let bar = PresentBar(PresentState(line: "1 of 2", isPaused: false), on: screen) { _ in }
    // Also with Sosia shown in recordings: the buttons are the presenter's own.
    #expect(OverlayPanel.capturable || bar.sharingType == .none)
    #expect(bar.level > panel.level)
  }

  @Test func aSlideIsAsBigAsFits() {
    #expect(
      PresentModel.fitted(CGSize(width: 1_600, height: 900), in: CGSize(width: 800, height: 600))
        == CGRect(x: 0, y: 75, width: 800, height: 450))
  }

  /// Measured as it moves: SOSIA_FLASH=1. Two white slides, and a light that goes from one line to the next.
  @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_FLASH"] != nil))
  func nothingFlashesOnTheWay() async throws {
    func white() throws -> CGImage {
      let context = try #require(
        CGContext(
          data: nil, width: 400, height: 250, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
      context.setFillColor(CGColor(gray: 1, alpha: 1))
      context.fill(CGRect(x: 0, y: 0, width: 400, height: 250))
      return try #require(context.makeImage())
    }
    let model = PresentModel(.slide(try white()), size: CGSize(width: 400, height: 250), motion: true)
    let panel = PresentPanel(model, on: CGRect(x: -9_000, y: -9_000, width: 400, height: 250))
    panel.orderFrontRegardless()
    defer { panel.orderOut(nil) }
    let view = try #require(panel.contentView)
    /// How bright a corner that is never lit is, from 0 to 1.
    func corner() throws -> Double {
      let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: image)
      return Double(try #require(image.colorAt(x: image.pixelsWide - 4, y: image.pixelsHigh - 4)).brightnessComponent)
    }
    func samples() async throws -> [Double] {
      var seen: [Double] = []
      for _ in 0..<40 {
        try await Task.sleep(for: .milliseconds(16))
        seen.append(try corner())
      }
      return seen
    }
    try await Task.sleep(for: .milliseconds(500))
    model.scene = .slide(try white())
    let slides = try await samples()
    model.lit = CGRect(x: 20, y: 20, width: 200, height: 40)
    let on = try await samples()
    model.lit = CGRect(x: 20, y: 120, width: 200, height: 40)
    let along = try await samples()
    print(
      "slides", slides.min() ?? 0, "on", on.prefix(12).map { ($0 * 100).rounded() }, "along", along.min() ?? 0,
      along.max() ?? 1)
    #expect((slides.min() ?? 0) > 0.98)
    #expect((along.max() ?? 1) - (along.min() ?? 0) < 0.02)
  }

  /// Writes them to a folder, to look at: SOSIA_WIDGET_PICTURES=<folder with page.png>.
  @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"] != nil))
  func pictures() throws {
    let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"]))
    let size = CGSize(width: 1_440, height: 900)
    let page = NSImage(contentsOf: folder.appending(path: "page.png"))
    let slide = try #require(page?.cgImage(forProposedRect: nil, context: nil, hints: nil))
    let window = CGRect(x: 160, y: 90, width: 1_120, height: 680)
    let scenes: [(String, PresentScene, CGRect?)] = [
      ("title", .title("Tide for the board", "For the board"), nil), ("window", .window(window), nil),
      ("lit", .window(window), CGRect(x: 700, y: 300, width: 300, height: 90)), ("slide", .slide(slide), nil),
      ("slide-lit", .slide(slide), CGRect(x: 300, y: 200, width: 420, height: 160)),
    ]
    for (name, scene, lit) in scenes {
      let model = PresentModel(scene, size: size, motion: false)
      model.lit = lit
      let state = PresentState(
        line: "2 of 6 · Invoices",
        note: name == "lit" ? "nothing here is called “Customer”. Put it right and press Go on." : nil,
        isPaused: name == "lit", hint: "Say “Echo” and ask")
      let view = ZStack(alignment: .bottom) {
        if let page { Image(nsImage: page).resizable().frame(width: size.width, height: size.height) }
        PresentView(model: model)
        PresentBarView(model: PresentBar.Model(state) { _ in }).padding(.bottom, 14)
      }
      let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
      host.frame = CGRect(origin: .zero, size: size)
      host.layoutSubtreeIfNeeded()
      let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: image)
      try #require(image.representation(using: .png, properties: [:])).write(
        to: folder.appending(path: "present-\(name).png"))
    }
  }
}

/// The product's name over its page, and the bar at the end (plan 112). Looked at: SOSIA_WIDGET_PICTURES=folder.
@Suite struct PresentNameTests {
  @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"] != nil))
  func pictures() throws {
    let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"]))
    func keep(_ view: some View, _ name: String) throws {
      let renderer = ImageRenderer(content: view)
      renderer.scale = 2
      let image = try #require(renderer.cgImage)
      try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        .write(to: folder.appending(path: name))
    }
    let size = CGSize(width: 1_440, height: 900)
    let model = PresentModel(.window(CGRect(x: 0, y: 118, width: 1_440, height: 782)), size: size, motion: false)
    model.name = "Tally"
    try keep(PresentView(model: model).background(.white), "name.png")
    let states = [
      PresentState(line: "2 of 5 · Maya takes Saturday", isPaused: false, hint: "Say “Echo” and ask"),
      PresentState(
        line: "Questions", note: "Ask away. No name needed.", isPaused: true, isOver: true, hasClose: true),
      PresentState(line: "Finished", isPaused: true, isOver: true, hint: "Say “Echo” and ask"),
      PresentState(line: "Finished", note: "Stop your recording, then press End.", isPaused: true, isOver: true),
    ]
    let bars = VStack(spacing: 20) {
      ForEach(states.indices, id: \.self) { PresentBarView(model: PresentBar.Model(states[$0], act: { _ in })) }
    }
    try keep(bars.padding(20).background(.gray), "bars.png")
  }
}
