import AppKit
import Safety
import SwiftUI

/// The finished list (plan 106): each thing shown on its own picture, lit where the owner pointed. What it holds was said and
/// seen: never logged.
nonisolated public struct ReviewSheet: Equatable, Sendable {
  public struct Item: Equatable, Sendable, Identifiable {
    public let id: Int
    public var title: String
    public var said: [String]
    public var called: String?
    public var couldBe: String?
    /// For VoiceOver, and where there is no picture.
    public var place: String
    public var picture: URL?
    /// In the picture, from 0 to 1.
    public var box: CGRect?
    /// Where the window was, in Quartz.
    public var window: CGRect?
    public var isDropped: Bool

    public init(
      id: Int, title: String, said: [String], called: String? = nil, couldBe: String? = nil, place: String,
      picture: URL? = nil, box: CGRect? = nil, window: CGRect? = nil, isDropped: Bool = false
    ) {
      (self.id, self.title, self.said, self.called, self.couldBe) = (id, title, said, called, couldBe)
      (self.place, self.picture, self.box, self.window, self.isDropped) = (place, picture, box, window, isDropped)
    }
  }

  /// One place, before and after (plan 107).
  public struct Compared: Equatable, Sendable {
    public var id: Int
    public var after: URL
    /// No difference can be seen there.
    public var isSame: Bool
    /// Its box would be in the wrong place now.
    public var isResized: Bool

    public init(id: Int, after: URL, isSame: Bool, isResized: Bool = false) {
      (self.id, self.after, self.isSame, self.isResized) = (id, after, isSame, isResized)
    }
  }

  public var subject: String
  public var items: [Item]
  /// The button that sends it: "Send 3 to Claude Code". Nil when it can't be sent.
  public var send: String?
  /// With one, that is all that shows.
  public var compared: Compared?

  public init(subject: String, items: [Item], send: String? = nil, compared: Compared? = nil) {
    (self.subject, self.items, self.send, self.compared) = (subject, items, send, compared)
  }
}

/// What the owner does with the list, by hand.
nonisolated public enum ReviewDeed: Equatable, Sendable {
  case title(Int, String), drop(Int), putBack(Int), join(Int, into: Int), finder, throwAway, close
  case send
  /// Of the one shown before and after; `later` only takes it off the screen.
  case settle(Int, isGood: Bool), later
}

/// Where the parts go, in the screen's points from its top left. Pure.
nonisolated struct ReviewLayout: Equatable {
  static let card: CGFloat = 300
  static let cardHeight: CGFloat = 250
  static let dock: CGFloat = 34

  var picture: CGRect
  var lit: CGRect?
  /// The card's top left.
  var card: CGPoint
  var dockY: CGFloat

  /// `window` is where the window was on this screen; `shape` is the picture's.
  init(screen: CGSize, window: CGRect?, shape: CGSize, box: CGRect?) {
    let room = CGRect(x: 24, y: 56, width: screen.width - 48, height: screen.height - 56 - Self.dock - 48)
    if let window, room.insetBy(dx: -1, dy: -1).contains(window) {
      picture = window
    } else {
      // It filled the screen, or was on another: as big as fits, in the middle.
      let share = min(1, room.width / max(shape.width, 1), room.height / max(shape.height, 1))
      let size = CGSize(width: shape.width * share, height: shape.height * share)
      picture = CGRect(
        x: room.midX - size.width / 2, y: room.midY - size.height / 2, width: size.width, height: size.height)
    }
    dockY = min(picture.maxY + 14, screen.height - Self.dock - 20)
    lit = box.map { [picture] in
      CGRect(
        x: picture.minX + $0.minX * picture.width, y: picture.minY + $0.minY * picture.height,
        width: $0.width * picture.width, height: $0.height * picture.height
      ).insetBy(dx: -6, dy: -6).intersection(picture)
    }
    let by = lit ?? CGRect(x: picture.maxX - Self.card - 46, y: picture.minY + 40, width: 0, height: 0)
    let top = min(max(by.minY - 6, 16), max(16, dockY - Self.cardHeight - 12))
    if by.maxX + 24 + Self.card < screen.width - 16 {
      card = CGPoint(x: by.maxX + 24, y: top)
    } else if by.minX - 24 - Self.card > 16 {
      card = CGPoint(x: by.minX - 24 - Self.card, y: top)
    } else {
      // No room beside it: over the page, away from what is lit.
      let above = by.minY - Self.cardHeight - 14
      card = CGPoint(
        x: min(by.maxX, picture.maxX - 20) - Self.card,
        y: above > 16 ? above : min(by.maxY + 14, dockY - Self.cardHeight - 12))
    }
  }
}

@Observable
final class ReviewModel {
  var sheet: ReviewSheet
  var open: Int
  var seen: Set<Int>
  /// The next number clicked is the one the open one belongs with.
  var isJoining = false
  /// The title being changed.
  var draft: String?
  /// Asked once more before the whole review goes.
  var asksToThrow = false
  var pictures: [Int: NSImage] = [:]
  var after: NSImage?
  var motion: Bool
  let screen: CGSize
  /// The screen's top left in Quartz.
  let corner: CGPoint
  var act: (ReviewDeed) -> Void = { _ in }

  init(sheet: ReviewSheet, screen: CGSize, corner: CGPoint, motion: Bool) {
    (self.sheet, self.screen, self.corner, self.motion) = (sheet, screen, corner, motion)
    open = sheet.items.first?.id ?? 0
    seen = [sheet.items.first?.id ?? 0]
    load()
  }

  var item: ReviewSheet.Item? { sheet.items.first { $0.id == open } }

  var layout: ReviewLayout {
    let window = item?.window?.offsetBy(dx: -corner.x, dy: -corner.y)
    let shape = window?.size ?? pictures[open]?.size ?? CGSize(width: 900, height: 560)
    return ReviewLayout(screen: screen, window: window, shape: shape, box: item?.box)
  }

  /// The two pictures beside each other, as big as fits.
  var pair: (before: CGRect, after: CGRect) {
    let shape = pictures[open]?.size ?? CGSize(width: 900, height: 560)
    let room = CGSize(width: (screen.width - 24 * 3) / 2, height: screen.height - 56 - 170)
    let share = min(1, room.width / max(shape.width, 1), room.height / max(shape.height, 1))
    let size = CGSize(width: shape.width * share, height: shape.height * share)
    let top = 56 + (room.height - size.height) / 2 + 24
    return (
      CGRect(x: screen.width / 2 - 12 - size.width, y: top, width: size.width, height: size.height),
      CGRect(x: screen.width / 2 + 12, y: top, width: size.width, height: size.height)
    )
  }

  private func load() {
    if let compared = sheet.compared {
      open = compared.id
      after = NSImage(contentsOf: compared.after)
    }
    for item in sheet.items where pictures[item.id] == nil {
      pictures[item.id] = item.picture.flatMap(NSImage.init(contentsOf:))
    }
  }

  func take(_ new: ReviewSheet) {
    sheet = new
    load()
    if item == nil { open = new.items.first?.id ?? 0 }
  }

  func go(to id: Int) {
    guard sheet.compared == nil else { return }
    keepTitle()
    asksToThrow = false
    if isJoining, id != open, sheet.items.first(where: { $0.id == id })?.isDropped == false {
      let from = open
      isJoining = false
      open = id
      act(.join(from, into: id))
    } else {
      isJoining = false
      open = id
    }
    seen.insert(open)
  }

  func step(_ by: Int) {
    let items = sheet.items
    guard let here = items.firstIndex(where: { $0.id == open }), !items.isEmpty else { return }
    go(to: items[(here + by + items.count) % items.count].id)
  }

  func keepTitle() {
    guard let new = draft?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
    draft = nil
    if !new.isEmpty, new != item?.title { act(.title(open, new)) }
  }
}

/// Covers one screen. It takes the keyboard for the arrows and Esc without making Sosia the active app.
final class ReviewPanel: StagePanel {
  let model: ReviewModel
  private var isOver = false

  init(_ model: ReviewModel, on screen: CGRect) {
    self.model = model
    super.init(
      contentRect: screen, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    isFloatingPanel = true
    becomesKeyOnlyIfNeeded = false
    // Under the island and any question.
    level = Overlay.transcriptLevel
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    backgroundColor = .clear
    isOpaque = false
    hasShadow = false
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    animationBehavior = .none
    sharingType = OverlayPanel.sharing
    appearance = NSAppearance(named: .darkAqua)
    contentView = FirstMouseHostingView(rootView: ReviewView(model: model))
    setFrame(screen, display: false)
  }

  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }

  /// The list is the owner's: nothing Sosia presses lands on it (SPEC §11).
  override func sendEvent(_ event: NSEvent) {
    if let cg = event.cgEvent, SyntheticMarker.isOurs(cg) { return }
    if event.type == .keyDown, !(firstResponder is NSText) {
      switch event.keyCode {
      case 123: return model.step(-1)
      case 124: return model.step(1)
      case 53: return finish()
      default: break
      }
    }
    super.sendEvent(event)
  }

  /// Esc while a title is being changed leaves the title.
  override func cancelOperation(_: Any?) {
    if model.draft != nil { model.draft = nil } else { finish() }
  }

  private func finish() {
    guard !isOver else { return }
    isOver = true
    model.keepTitle()
    model.act(model.sheet.compared == nil ? .close : .later)
  }
}
