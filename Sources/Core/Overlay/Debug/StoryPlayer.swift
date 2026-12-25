// The story from docs/skydive-style-assistant-spec/mockups/src/shared/mock.js (STATES, YOU, SAY, STEPS, CUR,
// CLICKS, FLAGS and level()), played natively for the visual check in docs/plan/07-edge-look.md. Only the overlay
// plays: there is no fake desktop, so the pointer's targets are the mockup's points scaled to the screen.

#if DEBUG
  import AppKit
  import WidgetFacts

  /// Plays the mockup's 22.5 s story on the real overlay:
  /// `Sosia --debug-story [--at ms] [--pause] [--quiet] [--dark | --light] [--widgets]`. `--quiet` shows replies on screen, with
  /// the pill, the reply in its note, a note beside a control and one being written (plans 24, 54 and 56). Debug builds
  /// only.
  public final class StoryPlayer {
    private let overlay: Overlay
    private let pause: Bool
    private let quiet: Bool
    private var t: Double
    private var timer: Timer?
    private var last = CACurrentMediaTime()
    private var confirming = false
    private var shownPhase: (OverlayPhase, String?)?
    /// The quiet story's move of its callout, cancelled when the overlay sleeps.
    private var quietMove: Task<Void, Never>?
    private var noteWriting: Task<Void, Never>?

    /// Shows example widgets over the story (plan 57), the written one a line at a time.
    public func showWidgets() {
      for kind in [WidgetKind.weather, .trip] { overlay.showWidget(overlay.startWidget(), .example(kind)) }
      let id = overlay.startWidget()
      var card = WidgetCard.example(.written)
      let blocks = card.blocks
      Task { [overlay] in
        for count in 0...blocks.count {
          card.blocks = Array(blocks.prefix(count))
          overlay.showWidget(id, card, isOpen: count < blocks.count)
          try? await Task.sleep(for: .milliseconds(300))
        }
      }
    }

    public init(overlay: Overlay, at: Double?, pause: Bool, quiet: Bool = false) {
      self.overlay = overlay
      self.pause = pause
      self.quiet = quiet
      t = at ?? 0
    }

    public func start() {
      tick()
      let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
        // Safe: the timer is added to the main run loop below, so it fires on the main thread.
        MainActor.assumeIsolated { self?.tick() }
      }
      RunLoop.main.add(timer, forMode: .common)
      self.timer = timer
    }

    // MARK: - The story, in ms

    static let length = 22_500.0
    static let states: [(Double, OverlayPhase)] = [
      (0, .idle), (1200, .listening), (2000, .hearing), (5400, .working), (12300, .speaking), (14900, .waiting),
      (16700, .working), (17500, .speaking), (19000, .listening), (21200, .idle),
    ]
    static let you: [(Double, Double, String)] = [
      (2000, 3300, "Find the Q3 invoice from Northwind and tell them it’s approved")
    ]
    static let say: [(Double, Double, String)] = [
      (12300, 2400, "The reply’s drafted. Press Return to send it."), (17500, 1300, "Sent. Anything else?"),
    ]
    static let steps: [(Double, String)] = [
      (3300, "Searching Mail"), (6000, "Opening the invoice"), (8000, "Drafting a reply"), (12300, "Reply drafted"),
      (16700, "Sending"), (17500, "Sent"),
    ]
    /// The pointer's targets on the mockup's 1440 × 900 stage, from mock.css's layout (Mail at 110, 132).
    static let park = CGPoint(x: 1040, y: 520)
    static let cursor: [(Double, CGPoint)] = [
      (0, park), (3300, CGPoint(x: 940, y: 155)), (6000, CGPoint(x: 428, y: 224)), (8000, CGPoint(x: 735, y: 155)),
      (8900, CGPoint(x: 757, y: 565)), (12700, CGPoint(x: 1054, y: 612)), (18300, park),
    ]
    static let clicks: [Double] = [3950, 6650, 8650, 16750]
    static let on = 1000.0..<21400.0
    static let acting = 3300.0..<18900.0
    static let confirm = 14900.0..<16700.0
    /// The reply box, which the light gathers round while it waits.
    static let replyBox = CGRect(x: 604, y: 515, width: 490, height: 123)

    static func last<T>(_ list: [(Double, T)], _ t: Double) -> T {
      var value = list[0].1
      for (start, item) in list where start <= t { value = item }
      return value
    }

    /// The mockup's simulated voice level.
    static func level(_ phase: OverlayPhase, _ t: Double) -> Float {
      guard phase == .hearing || phase == .speaking else { return 0 }
      let a = abs(sin(t / 97) * sin(t / 231))
      let b = 0.5 + 0.5 * sin(t / 53)
      return Float(min(max(0.16 + 0.64 * a + 0.2 * a * b, 0), 1))
    }

    /// The words so far: one at a time over `duration`; the user's last two are provisional until they finish.
    static func caption(_ t: Double) -> Caption? {
      for (start, duration, text) in you where t >= start && t < start + duration + 800 {
        return words(.you, text, (t - start) / duration)
      }
      for (start, duration, text) in say where t >= start && t < start + duration + 1100 {
        return words(.sosia, text, (t - start) / duration)
      }
      return nil
    }

    /// With `--quiet`, Sosia's words so far, in the reply's note (plan 56). Spoken, they aren't shown.
    private func show(_ caption: Caption?) {
      guard quiet else { return }
      let line = Self.say.firstIndex { t >= $0.0 && t < $0.0 + $0.1 + 1100 }
      overlay.showReply(
        line.flatMap { index in
          let isDone = t >= Self.say[index].0 + Self.say[index].1
          return caption.map {
            // Every other word is still half one, as from a model.
            ShownReply(id: index, text: $0.text + (isDone ? "" : " "), isDone: isDone, asks: isDone && $0.isQuestion)
          }
        })
    }

    /// A note written as a model writes one: in bursts, cut anywhere (plan 54).
    private func write() {
      noteWriting?.cancel()
      noteWriting = Task { [weak overlay] in
        guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
        overlay?.startNote(NoteRequest("", tag: MarkTag(id: 2)))
        var words = ""
        let whole =
          "# Fly it further\n- Fold every crease sharp and even, so both wings match.\n- Add weight to the nose "
          + "with extra folds or a paperclip.\n- Bend the back edges of the wings up slightly for lift."
        for (index, character) in whole.enumerated() {
          words.append(character)
          guard index % 23 == 22 else { continue }
          overlay?.writeNote(2, words)
          guard (try? await Task.sleep(for: .milliseconds(index % 3 == 0 ? 260 : 60))) != nil else { return }
        }
        overlay?.endNote(2, whole)
      }
    }

    private static func words(_ source: Caption.Source, _ text: String, _ progress: Double) -> Caption {
      let all = text.split(separator: " ")
      let count = max(1, Int((Double(all.count) * min(max(progress, 0), 1)).rounded(.up)))
      let shown = all.prefix(count).joined(separator: " ")
      return Caption(source, shown, provisionalWords: source == .you && progress < 1 ? 2 : 0)
    }

    /// Where the pointer is at `t`, on the mockup's stage: an ease-in-out move with an arc, as mock.js draws it.
    static func pointer(_ t: Double) -> CGPoint {
      var index = 0
      for (i, item) in cursor.enumerated() where item.0 <= t { index = i }
      let to = cursor[index].1
      let from = index > 0 ? cursor[index - 1].1 : to
      let p = Curves.inOutCubic((t - cursor[index].0) / 720)
      let distance = hypot(to.x - from.x, to.y - from.y)
      return CGPoint(
        x: from.x + (to.x - from.x) * p,
        y: from.y + (to.y - from.y) * p - sin(.pi * p) * Tokens.Pointer.lift(distance: distance))
    }

    /// A screen busy in its middle third.
    private nonisolated static func page(_ frame: CGRect) -> BusyMap {
      let columns = Int((frame.width / BusyMap.cell).rounded(.up))
      let rows = Int((frame.height / BusyMap.cell).rounded(.up))
      let busy = (0..<columns * rows).map { (columns / 3..<columns * 2 / 3).contains($0 % columns) }
      return BusyMap(
        frame: frame, columns: columns, rows: rows, busy: busy, brightness: busy.map { _ in 240 })
    }

    // MARK: - Playing

    private func tick() {
      let now = CACurrentMediaTime()
      if !pause { t = (t + (now - last) * 1000).truncatingRemainder(dividingBy: Self.length) }
      last = now
      guard let screen = NSScreen.screens.first else { return }
      let on = Self.on.contains(t)
      if on && !overlay.isAwake {
        shownPhase = nil
        overlay.wake(on: screen)
        if quiet {
          // A page with its words in the middle, so the reply's spark has somewhere to go.
          overlay.quietSpace = { Self.page($0) }
          overlay.setQuiet(true)
          // A callout to a small control, then moved on to the next one (plans 24 and 25).
          let scale = CGSize(width: screen.frame.width / 1440, height: screen.frame.height / 900)
          let control = { (x: CGFloat, y: CGFloat) in
            CGRect(x: x * scale.width, y: y * scale.height, width: 36 * scale.width, height: 24 * scale.height)
          }
          overlay.note(
            NoteRequest(
              "Click Record, then say a short phrase.", anchor: control(420, 300), tag: MarkTag(id: 1, name: "step"),
              size: .small, line: true))
          quietMove?.cancel()
          quietMove = Task { [weak overlay] in
            guard (try? await Task.sleep(for: .seconds(4))) != nil else { return }
            _ = overlay?.changeMarks([
              MarkChange(.id(1), text: "Play it back and check the sound.", to: control(900, 520))
            ])
          }
          write()
        }
      } else if !on && overlay.isAwake {
        confirming = false
        quietMove?.cancel()
        noteWriting?.cancel()
        overlay.sleep()
      }
      guard overlay.isAwake else { return }
      let phase = Self.last(Self.states, t)
      let step = phase == .working && Self.acting.contains(t) && t >= Self.steps[0].0 ? Self.last(Self.steps, t) : nil
      if shownPhase?.0 != phase || shownPhase?.1 != step {
        shownPhase = (phase, step)
        overlay.setPhase(phase, step: step)
      }
      overlay.levelOverride = Self.level(phase, t)
      show(Self.caption(t))
      let scale = CGSize(width: screen.frame.width / 1440, height: screen.frame.height / 900)
      func ax(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * scale.width, y: p.y * scale.height) }
      let wantsConfirm = Self.confirm.contains(t)
      if wantsConfirm && !confirming {
        confirming = true
        let box = Self.replyBox
        let frame = CGRect(
          x: box.minX * scale.width, y: box.minY * scale.height, width: box.width * scale.width,
          height: box.height * scale.height)
        overlay.showConfirm(
          ConfirmCard(summary: "Send this reply to Dana?", button: "Send", frame: frame), takesKeys: false
        ) { _ in }
      } else if !wantsConfirm && confirming {
        confirming = false
        overlay.hideConfirm()
      }
      if Self.acting.contains(t) {
        let click = Self.clicks.first { t >= $0 && t < $0 + 520 }
        overlay.storyPointer(
          at: ax(Self.pointer(t)), pressed: click.map { t < $0 + 140 } ?? false,
          ripple: click.map { (t - $0) / 520 })
      } else {
        overlay.hidePointer()
      }
    }
  }
#endif
