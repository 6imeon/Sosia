import AppKit

/// A note's own small panel (plan 24): kept out of screen capture like every overlay panel, and taking clicks only
/// while the pointer is over the note and Sosia lets it. It is bigger than the card, so the card can grow without the
/// window being resized (plan 54). One is made ahead of time, so a note's first word waits for nothing.
final class NotePanel {
  /// The card's room to grow before the panel must.
  private static let room = CGSize(width: 360, height: 420)

  let panel: OverlayPanel
  let card = NoteCard(frame: .zero)
  /// The card's top-left corner, AppKit points.
  private(set) var corner = CGPoint.zero
  /// The card at the size it is growing to, AppKit points.
  var box: CGRect {
    CGRect(x: corner.x, y: corner.y - card.box.height, width: card.box.width, height: card.box.height)
  }
  private var canvas = NotePanel.room
  private var shownAt: ContinuousClock.Instant?

  init() {
    panel = OverlayPanel(frame: CGRect(origin: .zero, size: Self.room), interactive: false)
    // Under the island, the confirm row and the stages: a note never hides a question or the ring round its target,
    // even when the island grows after the note was placed.
    panel.level = Overlay.transcriptLevel
    panel.contentView = card
  }

  /// Goes on screen with nothing to see, so its first word has only to be drawn: the window server can take several
  /// milliseconds to bring a window up (plan 56).
  func standBy() {
    panel.alphaValue = 1
    panel.orderFrontRegardless()
  }

  /// Room for a card of `size` to grow, but only on its own screen: a window mostly on another display shows there and
  /// not here.
  static func canvas(for size: CGSize, at corner: CGPoint, on screen: CGRect) -> CGSize {
    CGSize(
      width: max(size.width, min(room.width, screen.maxX - corner.x)),
      height: max(size.height, min(room.height, corner.y - screen.minY)))
  }

  /// The panel's frame: its card's top-left corner stays put whatever the size.
  private var frame: CGRect {
    let margin = Tokens.ScreenNote.margin
    return CGRect(
      x: corner.x - margin, y: corner.y - canvas.height - margin, width: canvas.width + 2 * margin,
      height: canvas.height + 2 * margin)
  }

  /// Shows `content` with the card's top-left at `corner` on `screen`. `size` is the card's when all of it is on. A
  /// note that moves glides there (plan 25); with Reduce Motion, or if it has only just appeared, it jumps.
  func show(_ content: NoteCard.Content, at corner: CGPoint, size: CGSize, on screen: CGRect) {
    let moved = corner != self.corner
    self.corner = corner
    let canvas = Self.canvas(for: size, at: corner, on: screen)
    let resized = canvas != self.canvas
    self.canvas = canvas
    let seen = shownAt.map { $0 + .milliseconds(100) < .now } ?? false
    if moved, seen, !content.display.reduceMotion {
      let (panel, frame) = (panel, frame)
      NSAnimationContext.runAnimationGroup { context in
        context.duration = Tokens.Time.glide
        context.timingFunction = Curves.easeOutTiming
        panel.animator().setFrame(frame, display: true)
      }
    } else if moved || resized || shownAt == nil {
      panel.setFrame(frame, display: false)
    }
    card.show(content)
    guard shownAt == nil else { return }
    shownAt = .now
    if !panel.isVisible { standBy() }
  }

  /// Takes clicks, and shows its close button, only when `open`.
  func setOpen(_ open: Bool) {
    if panel.ignoresMouseEvents == open { panel.ignoresMouseEvents = !open }
    if card.close.shown != open { card.close.shown = open }
  }

  /// Fades out, then goes. `shrinking`: into its first word on the way.
  func close(shrinking: Bool = false) {
    setOpen(false)
    if shrinking { card.shrink(over: Tokens.Time.markFade) }
    let panel = panel
    NSAnimationContext.runAnimationGroup(
      { context in
        context.duration = Tokens.Time.markFade
        panel.animator().alphaValue = 0
      },
      completionHandler: {
        // Safe: AppKit runs an animation group's completion on the main thread.
        MainActor.assumeIsolated { panel.orderOut(nil) }
      })
  }
}
