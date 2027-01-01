import AppKit
import Safety
import SwiftUI

/// What the room sees while Sosia presents (plan 111).
nonisolated public enum PresentScene: Sendable {
  /// Nothing of the screen: a title on the dark.
  case title(String, String?)
  /// One window, or the page in it (Quartz); the rest of the screen is dark. Nil: it isn't there yet.
  case window(CGRect?)
  /// A page of a deck.
  case slide(CGImage)
  /// A diagram that answers a question.
  case board(PresentBoard)
}

nonisolated public enum PresentDeed: Sendable { case back, pause, goOn, skip, close, end }

/// The buttons, and where it is.
nonisolated public struct PresentState: Equatable, Sendable {
  public var line: String
  /// Why it waits, when that is worth saying.
  public var note: String?
  public var isPaused: Bool
  /// How to ask it something.
  public var hint: String?
  /// Every scene has been shown: there is nothing to go back or on to, only an end.
  public var isOver: Bool
  /// It has closing words, not said yet.
  public var hasClose: Bool

  public init(
    line: String, note: String? = nil, isPaused: Bool, isOver: Bool = false, hasClose: Bool = false, hint: String? = nil
  ) {
    (self.line, self.note, self.isPaused, self.hint) = (line, note, isPaused, hint)
    (self.isOver, self.hasClose) = (isOver, hasClose)
  }
}

@Observable
final class PresentModel {
  var scene: PresentScene {
    didSet {
      if case .slide(let image) = oldValue, case .slide = scene { before = image } else { before = nil }
    }
  }
  /// The slide the new one fades in over, so that it never gets darker on the way.
  private(set) var before: CGImage?
  /// Which product the window is, when there is more than one.
  var name: String?
  /// What is lit, in the screen's points from its top left.
  var lit: CGRect?
  let motion: Bool
  let size: CGSize

  init(_ scene: PresentScene, size: CGSize, motion: Bool) {
    (self.scene, self.size, self.motion) = (scene, size, motion)
  }

  /// Where a slide goes: as big as fits, in the middle.
  static func fitted(_ shape: CGSize, in size: CGSize) -> CGRect {
    let share = min(size.width / max(shape.width, 1), size.height / max(shape.height, 1))
    let fit = CGSize(width: shape.width * share, height: shape.height * share)
    return CGRect(
      x: (size.width - fit.width) / 2, y: (size.height - fit.height) / 2, width: fit.width, height: fit.height)
  }
}

/// Covers one screen but for what is presented. Clicks go through it. Others see it when the screen is shared, whatever the
/// owner chose for the rest of Sosia (plan 101): without it they would see what it hides.
final class PresentPanel: StagePanel {
  let model: PresentModel

  init(_ model: PresentModel, on screen: CGRect) {
    self.model = model
    super.init(contentRect: screen, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    isFloatingPanel = true
    // Under everything else of Sosia's: its pointer, the island and any question.
    level = NSWindow.Level(rawValue: Overlay.transcriptLevel.rawValue - 1)
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    backgroundColor = .clear
    isOpaque = false
    hasShadow = false
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    animationBehavior = .none
    sharingType = .readOnly
    ignoresMouseEvents = true
    contentView = NSHostingView(rootView: PresentView(model: model))
    setFrame(screen, display: false)
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

/// Back, pause, on, end. The room never sees it.
final class PresentBar: StagePanel {
  @Observable final class Model {
    var state: PresentState
    var act: (PresentDeed) -> Void
    init(_ state: PresentState, act: @escaping (PresentDeed) -> Void) { (self.state, self.act) = (state, act) }
  }

  static let size = CGSize(width: 520, height: 92)
  let model: Model

  init(_ state: PresentState, on screen: CGRect, act: @escaping (PresentDeed) -> Void) {
    model = Model(state, act: act)
    let frame = CGRect(
      x: screen.midX - Self.size.width / 2, y: screen.minY + 14, width: Self.size.width, height: Self.size.height)
    super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    isFloatingPanel = true
    becomesKeyOnlyIfNeeded = true
    level = .screenSaver
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    backgroundColor = .clear
    isOpaque = false
    hasShadow = false
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    animationBehavior = .none
    sharingType = OverlayPanel.capturable ? .readOnly : .none
    ignoresMouseEvents = true
    contentView = FirstMouseHostingView(rootView: PresentBarView(model: model))
  }

  func setOpen(_ open: Bool) { if ignoresMouseEvents == open { ignoresMouseEvents = !open } }

  /// Nothing Sosia presses lands on it (SPEC §11).
  override func sendEvent(_ event: NSEvent) {
    if let cg = event.cgEvent, SyntheticMarker.isOurs(cg) { return }
    super.sendEvent(event)
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}
