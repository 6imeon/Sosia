#if DEBUG
  import AXKit
  import AppKit
  import Eyes
  import Hands
  import Safety

  /// `--debug-tabs <pid> --out <file> --page <address>`: whether Sosia finds and closes the very tabs it opened, in a browser
  /// that stays behind (plan 109). Give it a browser of your own with an empty profile: `scripts/measure/tabs.sh` does.
  enum TabProbe {
    private static func move(_ pid: pid_t, to place: CGRect) {
      var found: CFTypeRef?
      AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXMainWindowAttribute as CFString, &found)
      guard let found, CFGetTypeID(found) == AXUIElementGetTypeID() else { return }
      let window = unsafeDowncast(found, to: AXUIElement.self)
      // Chrome doesn't move while its tree is on.
      let app = AXUIElementCreateApplication(pid)
      AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse)
      defer { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) }
      var (origin, size) = (place.origin, place.size)
      for _ in 0..<2 {
        if let value = AXValueCreate(.cgPoint, &origin) {
          AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
        }
        if let value = AXValueCreate(.cgSize, &size) {
          AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
        }
      }
    }

    /// The test's page is pink to blue all over: along the top, in the middle and near the foot, nothing is grey.
    private static func isPage(_ image: CGImage) -> Bool {
      let picture = NSBitmapImageRep(cgImage: image)
      let (width, height) = (image.width, image.height)
      for y in [0, 1, height / 2, height - 30] {
        for x in stride(from: 40, to: width - 40, by: 7) {
          guard let colour = picture.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
          let parts = [colour.redComponent, colour.greenComponent, colour.blueComponent]
          if (parts.max() ?? 0) - (parts.min() ?? 0) < 0.3 { return false }
        }
      }
      return true
    }

    static func run(pid: pid_t, to out: String, open: @escaping (String) -> Void) async {
      var lines: [String] = []
      defer { try? lines.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8) }
      let app = AppInfo(pid: pid, bundleID: nil, name: "The browser")
      guard let hands = Hands(ax: AXService(), stop: StopController()) else { return }
      func tabs() async -> [BrowserTab] { await hands.tabs(in: app)?.tabs ?? [] }
      func say(_ what: String, _ isRight: Bool) {
        lines.append("\(isRight ? "right" : "WRONG"): \(what)")
      }
      var before = await tabs()
      say("\(before.count) tabs at first, \(before.filter(\.isShowing).count) showing", before.count == 3)
      let start = ContinuousClock.now
      for _ in 0..<20 { _ = await tabs() }
      lines.append("one read takes \(((ContinuousClock.now - start) / 20).wholeMilliseconds) ms")
      say("the same tabs have the same keys", await tabs().map(\.key) == before.map(\.key))

      func opened(_ page: String) async -> BrowserTab? {
        open(page)
        let known = Set(before.map(\.key))
        let start = ContinuousClock.now
        for _ in 0..<60 {
          let new = await tabs().filter { !known.contains($0.key) }
          if let one = new.first {
            lines.append("\(page) found after \((ContinuousClock.now - start).wholeMilliseconds) ms, \(new.count) new")
            return one
          }
          try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
      }
      func close(_ tab: BrowserTab, _ what: String, _ wanted: TabEnd) async {
        // The browser came forward as it opened the page: the closing must not bring it.
        if let finder = Apps.running(named: "com.apple.finder") { await AppLauncher().giveFront(to: finder) }
        try? await Task.sleep(for: .milliseconds(400))
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let start = ContinuousClock.now
        let end = await hands.close(tab: tab.key, in: app)
        let took = (ContinuousClock.now - start).wholeMilliseconds
        try? await Task.sleep(for: .milliseconds(200))
        let stayed = NSWorkspace.shared.frontmostApplication?.processIdentifier == front
        say("\(what): \(end) in \(took) ms, \(stayed ? "behind" : "CAME FORWARD")", end == wanted && stayed)
      }
      // One that shows.
      if let tab = await opened("four.html") {
        try? await Task.sleep(for: .milliseconds(600))
        say("its address is read", await hands.address(ofTab: tab.key, in: app)?.lastPathComponent == "four.html")
        await close(tab, "closed while it shows", .closed)
        await close(tab, "closed again", .gone)
      } else {
        say("a new tab is found", false)
      }
      say("the others are as they were", await tabs().map(\.key) == before.map(\.key))
      // One behind another.
      let first = await opened("four.html")
      before = await tabs()
      let second = await opened("one.html")
      if let first, let second {
        await close(first, "closed behind another", .closed)
        say("the other is still there", await tabs().contains { $0.key == second.key })
        await close(second, "and the other", .closed)
      }
      before = await tabs()
      // What a review sees: the page says its own size in its title.
      if let sized = await opened("size.html") {
        try? await Task.sleep(for: .seconds(1))
        let chrome = AppInfo(pid: pid, bundleID: "com.google.Chrome", name: "The browser")
        let eyes = Snapshotter(ax: AXService())
        // As when somebody speaks to Sosia.
        await eyes.warm(chrome) { true }
        let sight = ReviewSight.real(eyes) { _ in true }
        if let window = sight.window(pid, nil) {
          let warmed = ContinuousClock.now
          for _ in 0..<25 where await sight.area(chrome, window.frame) == .unsure {
            try? await Task.sleep(for: .milliseconds(200))
          }
          lines.append("its tree is there after \((ContinuousClock.now - warmed).wholeMilliseconds) ms")
          let start = ContinuousClock.now
          let area = await sight.area(chrome, window.frame)
          let took = (ContinuousClock.now - start).wholeMilliseconds
          let title = await sight.read(chrome, window.frame).title ?? ""
          let size = area.rect.map { "\(Int($0.width))x\(Int($0.height))" } ?? "unsure"
          say("the page is \(size) of \(window.frame.size), it says \(title); \(took) ms", title == size)
          let shot = await sight.shoot(chrome, window.id)
          say("a picture of the page alone", shot?.frame == area.rect)
          if let jpeg = shot.flatMap({ ImageEncoder.jpeg($0.image) }) {
            try? jpeg.write(to: URL(filePath: out + ".jpg"))
          }
        }
        // Every size a window can have, from a phone's to all of the screen, half off it, and on each screen there is.
        let places = NSScreen.screens.flatMap { screen -> [CGRect] in
          let top = (NSScreen.screens.first?.frame.maxY ?? 0) - screen.visibleFrame.maxY
          let (left, all) = (screen.visibleFrame.minX, screen.visibleFrame.size)
          return [
            CGRect(x: left + 40, y: top + 40, width: 500, height: 480),
            CGRect(x: left + 200, y: top + 20, width: 768, height: 700),
            CGRect(x: left + 10, y: top, width: 1_280, height: 720),
            CGRect(origin: CGPoint(x: left, y: top), size: all),
            CGRect(x: left + all.width - 400, y: top + 100, width: 900, height: 600),
            CGRect(x: left + 33.5, y: top + 51.5, width: 901.5, height: 633.5),
          ]
        }
        for place in places {
          move(pid, to: place)
          try? await Task.sleep(for: .milliseconds(600))
          guard let window = sight.window(pid, nil) else { continue }
          for _ in 0..<30 where await sight.area(chrome, window.frame) == .unsure {
            try? await Task.sleep(for: .milliseconds(100))
          }
          let area = await sight.area(chrome, window.frame).rect
          let title = await sight.read(chrome, window.frame).title ?? ""
          let shot = await sight.shoot(chrome, window.id)
          let size = area.map { "\(Int($0.width))x\(Int($0.height))" } ?? "unsure"
          let ratio = shot.map { CGFloat($0.image.width) / $0.frame.width } ?? 0
          let isWhole = shot.map { abs(CGFloat($0.image.height) - $0.frame.height * ratio) < 2 && isPage($0.image) }
          say(
            "window \(Int(window.frame.width))x\(Int(window.frame.height)) at \(Int(window.frame.minX)),\(Int(window.frame.minY)): page \(size), it says \(title)",
            title == size && shot?.frame == area && isWhole == true)
        }
        await eyes.restoreTrees()
        _ = await hands.close(tab: sized.key, in: app)
      }
      // Many, so that they are narrow.
      for _ in 0..<25 { open("two.html") }
      try? await Task.sleep(for: .seconds(4))
      let many = await tabs().filter { tab in !before.contains { $0.key == tab.key } }
      let start2 = ContinuousClock.now
      _ = await tabs()
      lines.append(
        "with \(many.count + before.count) tabs a read takes \((ContinuousClock.now - start2).wholeMilliseconds) ms")
      var closed = 0
      for tab in many where await hands.close(tab: tab.key, in: app) == .closed { closed += 1 }
      say("\(closed) of \(many.count) narrow tabs closed", closed == 25)
      say("the first three are left", await tabs().map(\.key) == before.map(\.key))
    }
  }
#endif
