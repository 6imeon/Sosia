import AppKit
import WidgetFacts

/// The owner's timers (plan 59). They run by the clock, whether Sosia is awake, asleep or stopped, and whether or not
/// their card is on the screen.
final class Timers {
  /// Shows a timer's card: the widget to change, or nil for a new one. Returns the widget's number.
  private let show: (Int?, WidgetCard) -> Int?
  private let close: (Int) -> Void
  private let ring: () -> Void

  private struct Running {
    var timer: Countdown
    var widget: Int?
    /// Rings when it is time. Nil while paused, and once rung.
    var waiting: Task<Void, Never>?
  }
  /// Oldest first.
  private var running: [Running] = []

  init(
    show: @escaping (Int?, WidgetCard) -> Int?, close: @escaping (Int) -> Void,
    ring: @escaping () -> Void = { Timers.bell() }
  ) { (self.show, self.close, self.ring) = (show, close, ring) }

  /// `widget`: the place kept for its card.
  func start(_ name: String, _ length: TimeInterval, in widget: Int?) -> WidgetCard {
    running.append(Running(timer: Countdown(name, length), widget: widget))
    return update(running.count - 1)
  }

  /// Every timer's name, oldest first.
  var names: [String] { running.map(\.timer.name) }

  /// Those with no card on the screen.
  var unseen: [Countdown] { running.filter { $0.widget == nil }.map(\.timer) }

  /// The model's ask, for the timer of that name. With no name, one that has rung, or the newest. Nil when there is none.
  func change(_ ask: Countdown.Ask, named name: String?) -> WidgetCard? {
    guard let index = index(name) else { return nil }
    return change(ask, at: index)
  }

  /// "pasta timer" finds Pasta, and "egg" finds Eggs.
  private func index(_ name: String?) -> Int? {
    guard let name else { return running.lastIndex { $0.timer.left() <= 0 } ?? running.indices.last }
    return running.lastIndex { $0.timer.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
      ?? running.lastIndex {
        $0.timer.name.localizedCaseInsensitiveContains(name) || name.localizedCaseInsensitiveContains($0.timer.name)
      }
  }

  /// The owner's click on its card.
  func clicked(_ ask: Countdown.Ask, widget: Int) {
    guard let index = running.firstIndex(where: { $0.widget == widget }) else { return }
    _ = change(ask, at: index)
  }

  /// Its card went without the owner's doing, as with a screen unplugged. The timer runs on.
  func lost(_ widget: Int) {
    guard let index = running.firstIndex(where: { $0.widget == widget }) else { return }
    running[index].widget = nil
  }

  private func change(_ ask: Countdown.Ask, at index: Int) -> WidgetCard {
    switch ask {
    case .stop:
      let gone = running.remove(at: index)
      gone.waiting?.cancel()
      if let widget = gone.widget { close(widget) }
      return WidgetCard(gone.timer.name, spoken: "I’ve stopped \(gone.timer.name).")
    case .pause: running[index].timer.pause()
    case .carryOn: running[index].timer.carryOn()
    case .add(let more): running[index].timer.add(more)
    case .start(let length): running[index].timer = Countdown(running[index].timer.name, length)
    }
    return update(index)
  }

  private func update(_ index: Int) -> WidgetCard {
    running[index].waiting?.cancel()
    running[index].waiting = nil
    let timer = running[index].timer
    let card = timer.card()
    // One whose card has gone gets another.
    running[index].widget = running[index].widget.flatMap { show($0, card) } ?? show(nil, card)
    if let ends = timer.ends, ends > .now {
      // By the wall clock, as the Mac may sleep meanwhile: then it rings when it wakes.
      running[index].waiting = Task { [weak self] in
        while ends > .now {
          guard (try? await Task.sleep(for: .seconds(min(ends.timeIntervalSinceNow, 60)))) != nil else { return }
        }
        self?.done(ends)
      }
    }
    return card
  }

  private func done(_ ends: Date) {
    guard let index = running.firstIndex(where: { $0.timer.ends == ends }) else { return }
    ring()
    _ = update(index)
  }

  /// Three soft bells, at the volume the owner has.
  static func bell() {
    Task {
      for _ in 0..<3 {
        NSSound(named: "Glass")?.play()
        // It lasts 1.65 seconds, and one still playing doesn't start again.
        try? await Task.sleep(for: .seconds(1.8))
      }
    }
  }
}
