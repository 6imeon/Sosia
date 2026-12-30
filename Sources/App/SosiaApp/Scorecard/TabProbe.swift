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

    /// Goes through a presentation's script the way Sosia's own steps do, in a browser that has its products open: each step, what
    /// should come of it, and each thing to light (plan 112). `file`: its show.json.
    static func script(_ file: String, pid: pid_t, to out: String) async {
      // Each line as it comes, so that what it hangs on shows. "end" is the last.
      var lines: [String] = [] {
        didSet { try? lines.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8) }
      }
      defer { lines.append("end") }
      let app = AppInfo(pid: pid, bundleID: "com.google.Chrome", name: "The browser")
      let ax = AXService()
      let eyes = Snapshotter(
        ax: ax, limits: .whole,
        isRisky: { node, app in
          RiskRules.wouldConfirmPress(
            TargetFacts(
              bundleID: app.bundleID, appName: app.name, role: node.axRole, label: node.label,
              identifier: node.identifier))
        })
      guard let hands = Hands(ax: ax, stop: StopController()),
        let data = FileManager.default.contents(atPath: file),
        let show = try? JSONDecoder().decode(Show.self, from: data)
      else { return }
      await eyes.warm(app) { true }
      func look() async throws -> UISnapshot { try await eyes.snapshot(of: app) }
      let runner = StepRunner(
        hooks: .init(
          look: look, settle: { try? await Task.sleep(for: .milliseconds(250)) },
          act: { tool, arguments in
            guard tool == "ui_act", case .object(let fields) = arguments, case .string(let id)? = fields["id"],
              let node = try? await look().nodes.first(where: { $0.id.description == id }),
              let action = UIAction(verb: "press", value: nil)
            else { return .notDone("this check only presses") }
            if node.flags.contains(.risk) { return .notDone("Sosia would ask first") }
            return (try? await hands.act(node.id, action)) == nil ? .notDone("it couldn't be pressed") : .text("ok")
          }, goesOn: { true }, tick: { _ in }))

      func go(_ step: ShowStep) async -> String? {
        let name = step.fields["to"] ?? ""
        guard let tab = await hands.tabs(in: app)?.tabs.first(where: { $0.title.contains(name) }),
          await hands.show(tab: tab.key, in: app)
        else { return "no tab of \(name)" }
        guard let then = step.fields["then"] else { return nil }
        for turn in 0..<60 {
          if let seen = try? await look(), !ControlFinder(seen).saying(then).isEmpty { return nil }
          if turn == 20 { _ = await hands.reload(app) }
          try? await Task.sleep(for: .milliseconds(200))
        }
        return "“\(then)” didn't come"
      }

      func take(_ step: ShowStep) async {
        var wrong: String?
        if step.goes {
          wrong = await go(step)
        } else if let listed = try? step.listed() {
          let end = await runner.run([listed], because: "user")
          if end != .done { wrong = StepRunner.words(end, [listed]) }
        }
        lines.append("\(wrong == nil ? "right" : "WRONG"): \(step.words)\(wrong.map { ": " + $0 } ?? "")")
      }

      for scene in show.scenes {
        for step in scene.start ?? [] { await take(step) }
        for beat in scene.beats {
          for step in beat.steps ?? [] { await take(step) }
          guard let light = beat.light, let on = light.on else { continue }
          let fields = ["do": "wait", "on": on, "role": light.role, "near": light.near].compactMapValues { $0 }
          var found: ControlFinder.Found = .none
          for _ in 0..<10 {
            if let listed = try? ShowStep(fields: fields).listed(), let seen = try? await look() {
              found = ControlFinder(seen).find(listed)
            }
            if case .one = found { break }
            try? await Task.sleep(for: .milliseconds(200))
          }
          if case .one = found {
            lines.append("right: lights “\(on)”")
          } else {
            lines.append("WRONG: light “\(on)”: \(found)")
          }
        }
      }
      await eyes.restoreTrees()
    }

    /// Only that a presentation finds its tabs again and can load a page once more (plan 112). Nothing comes forward.
    static func places(pid: pid_t, to out: String) async {
      var lines: [String] = []
      defer { try? lines.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8) }
      let app = AppInfo(pid: pid, bundleID: "com.google.Chrome", name: "The browser")
      guard let hands = Hands(ax: AXService(), stop: StopController()) else { return }
      func say(_ what: String, _ isRight: Bool) { lines.append("\(isRight ? "right" : "WRONG"): \(what)") }
      let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
      let tabs = await hands.tabs(in: app)?.tabs ?? []
      say("\(tabs.count) tabs", tabs.count == 3)
      for tab in tabs + tabs.reversed() {
        let start = ContinuousClock.now
        let isShown = await hands.show(tab: tab.key, in: app)
        let took = (ContinuousClock.now - start).wholeMilliseconds
        var page: String?
        for _ in 0..<20 where page == nil {
          page = await hands.address(ofTab: tab.key, in: app)?.lastPathComponent
          if page == nil { try? await Task.sleep(for: .milliseconds(50)) }
        }
        let now = await hands.tabs(in: app)?.tabs.first(where: \.isInFront)?.key
        say("shown in \(took) ms: \(page ?? "?")", isShown && now == tab.key)
      }
      if let counted = tabs.first(where: { $0.title.hasPrefix("loaded") }) {
        _ = await hands.show(tab: counted.key, in: app)
        func title() async -> String { await hands.tabs(in: app)?.tabs.first { $0.key == counted.key }?.title ?? "" }
        let before = await title()
        let isTold = await hands.reload(app)
        var after = before
        for _ in 0..<40 where after == before {
          try? await Task.sleep(for: .milliseconds(100))
          after = await title()
        }
        say("loaded again: “\(before)” then “\(after)”", isTold && after != before)
      } else {
        say("the page that counts is there", false)
      }
      say("a tab that isn't there isn't shown", await !hands.show(tab: 99_999, in: app))
      say("nothing came forward", NSWorkspace.shared.frontmostApplication?.processIdentifier == front)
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
