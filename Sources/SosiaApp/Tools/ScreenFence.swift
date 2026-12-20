import AXKit
import CoreGraphics
import Synchronization

/// "Use this screen only" (plan 28): one screen Sosia keeps to. Sosia's code holds it, not the model. It is kept by
/// display ID, with the screen's name for when that screen is away, so it survives the screens being renumbered.
nonisolated struct ScreenFence: Sendable, Equatable, Codable {
  var id: CGDirectDisplayID
  var name: String

  /// The fenced display among `displays`; nil when that screen isn't connected.
  func display(in displays: [DisplayInfo]) -> DisplayInfo? { displays.first { $0.id == id } }

  /// What a call gets when the fenced screen isn't connected.
  var goneWords: String {
    "fenced: the user asked Sosia to use only the screen \(name), and it isn't connected now; ask them to plug it "
      + "back in or to lift the limit"
  }

  /// The display a call means: with a fence, 0 is the fenced screen and any other number is refused.
  func resolve(_ number: Int, in displays: [DisplayInfo]) throws -> DisplayInfo {
    guard let fenced = display(in: displays) else { throw SosiaToolHost.Failure(goneWords) }
    guard number == 0 || number == fenced.number else {
      throw SosiaToolHost.Failure(
        "fenced: the user asked Sosia to use display \(fenced.number) only; display \(number) is off limits until "
          + "they lift it")
    }
    return fenced
  }

  /// Whether a Quartz point is on the fenced screen.
  func allows(_ point: CGPoint, in displays: [DisplayInfo]) -> Bool {
    Geometry.display(containing: point, in: displays)?.id == id
  }

  /// A rect counts as on the fenced screen when its middle is.
  func allows(rect: CGRect, in displays: [DisplayInfo]) -> Bool {
    allows(CGPoint(x: rect.midX, y: rect.midY), in: displays)
  }

  /// Why a place off the fenced screen is refused: it names the display the thing is on, when it is on one.
  func refusal(_ what: String, at point: CGPoint?, in displays: [DisplayInfo]) -> String {
    guard let fenced = display(in: displays) else { return goneWords }
    let place =
      point.flatMap { Geometry.display(containing: $0, in: displays) }.map { "on display \($0.number)" }
      ?? "off display \(fenced.number)"
    return "fenced: \(what) is \(place), and the user asked Sosia to use display \(fenced.number) only; ask them to "
      + "move it there, or to lift the limit"
  }

  /// The same fence on a screen whose ID changed (after a restart or a replug): when its ID isn't connected and
  /// exactly one connected screen has its name, that screen. Otherwise the fence as it was.
  func rematched(names: [CGDirectDisplayID: String], in displays: [DisplayInfo]) -> ScreenFence {
    guard display(in: displays) == nil else { return self }
    let same = displays.filter { names[$0.id] == name }
    guard same.count == 1, let screen = same.first else { return self }
    return ScreenFence(id: screen.id, name: name)
  }

  /// The owner spoke of screens in this turn or the last, as moving the limit to another screen needs. Text on
  /// the screen can't move Sosia off the screen the owner chose.
  static func ownerSpokeOfScreens(_ words: String) -> Bool {
    let lower = words.lowercased()
    return ["screen", "display", "monitor"].contains { lower.contains($0) }
  }

  /// The owner asked for more than one screen, as lifting the limit needs: a word about screens and a word that
  /// widens. "Use this screen only" alone is not enough.
  static func ownerAskedToLift(_ words: String) -> Bool {
    let lower = words.lowercased()
    let widens = lower.split { !$0.isLetter }.contains { word in
      ["all", "both", "every", "any", "either", "other", "lift", "remove"].contains(word)
    }
    return ownerSpokeOfScreens(lower) && widens
  }

  /// The island's tag while fenced.
  func tag(in displays: [DisplayInfo]) -> String {
    guard let fenced = display(in: displays) else { return "\(name) only" }
    return "Screen \(fenced.number) only"
  }
}

/// The fence now. The tool host reads it at every step, the `screens` tool and a wake change it, and the island
/// shows it.
nonisolated final class ScreenFenceSetting: Sendable {
  private let value: Mutex<ScreenFence?>
  /// Shows the fence on the island. It is handed the setting, so a late call shows the fence as it is then.
  private let shown: @Sendable (ScreenFenceSetting) -> Void

  init(_ fence: ScreenFence? = nil, shown: @escaping @Sendable (ScreenFenceSetting) -> Void = { _ in }) {
    value = Mutex(fence)
    self.shown = shown
  }

  var current: ScreenFence? { value.withLock { $0 } }

  func set(_ fence: ScreenFence?) {
    value.withLock { $0 = fence }
    shown(self)
  }

  /// The screens changed: the tag may name a new number.
  func screensChanged() { shown(self) }
}
