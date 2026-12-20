import AppKit
import SwiftUI

/// One note's state, read by its view (plan 24).
@Observable
final class NoteModel {
  var note: ScreenNote
  /// The note's tone, or the theme's when the note has none.
  var tone: NoteTone = .light
  /// The box's size, as `NoteMetrics` measured it, so the view and the hit test agree.
  var size: CGSize
  /// The pointer is over the note and the note takes clicks: the close button shows.
  var hovering = false
  var display = DisplayOptions()
  var onClose: () -> Void = {}

  init(note: ScreenNote, size: CGSize) {
    self.note = note
    self.size = size
  }
}

/// A note: the model's words in a solid box, light over dark areas and dark over bright ones, with a close button at
/// its top-right corner that shows while the pointer is over it (docs/research/screen-notes.md §3.3, §4).
struct NoteView: View {
  let model: NoteModel
  private typealias Look = Tokens.ScreenNote

  private var look: NoteLook { model.note.look(auto: model.tone) }
  private var light: Bool { look.tone == .light }
  private var fill: RGBA { look.fill }
  private var ink: RGBA { look.ink }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: Look.radius, style: .continuous)
    Text(NoteMetrics.shown(model.note.text))
      // The font `NoteMetrics` measures with, so the box fits the words.
      .font(Font(NoteMetrics.font(of: model.note) as CTFont))
      .foregroundStyle(ink.color)
      .lineSpacing(Look.lineSpacing)
      .frame(width: model.size.width - 2 * Look.padding.width, alignment: .leading)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, Look.padding.width)
      .padding(.vertical, Look.padding.height)
      .frame(width: model.size.width, height: model.size.height, alignment: .topLeading)
      .background {
        ZStack {
          shape.fill(fill.color)
          if model.display.increaseContrast {
            shape.strokeBorder(ink.opacity(0.4).color, lineWidth: 1)
          } else {
            shape.strokeBorder(RGBA(light ? 0x000000 : 0xFFFFFF, alpha: 0.08).color, lineWidth: 0.5)
          }
        }
        .shadow(color: RGBA(0x000000, alpha: 0.35).color, radius: 12, x: 0, y: 8)
      }
      .accessibilityElement(children: .combine)
      .accessibilityLabel("Sosia's note: \(model.note.text)")
      .overlay(alignment: .topTrailing) { close }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .environment(\.colorScheme, light ? .light : .dark)
  }

  /// A 22 pt round button whose centre sits 2 pt inside the box's corner. Hidden until the pointer is over the note,
  /// but always there for VoiceOver.
  private var close: some View {
    let offset = Look.closeSize / 2 - Look.closeInset
    return Button(action: model.onClose) {
      Image(systemName: "xmark")
        .font(.system(size: Look.closeIcon, weight: .bold))
        .foregroundStyle(Look.closeInk.color)
        .frame(width: Look.closeSize, height: Look.closeSize)
        .background(Circle().fill(Look.closeFill.color))
        .overlay(Circle().strokeBorder(RGBA(0xFFFFFF, alpha: light ? 0 : 0.25).color, lineWidth: 0.5))
        .shadow(color: RGBA(0x000000, alpha: 0.4).color, radius: 3, x: 0, y: 2)
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .opacity(model.hovering ? 1 : 0)
    .animation(model.display.reduceMotion ? nil : Curves.easeOut(Tokens.Time.markFade), value: model.hovering)
    .offset(x: offset, y: -offset)
    .accessibilityLabel("Close note")
  }
}

/// A note's own small panel: kept out of screen capture like every overlay panel, and taking clicks only while the
/// pointer is over the note and Sosia lets it (plan 24).
final class NotePanel {
  let panel: OverlayPanel
  let model: NoteModel
  /// The note's box, AppKit points.
  private(set) var box: CGRect

  init(_ note: ScreenNote, box: CGRect, tone: NoteTone, display: DisplayOptions, onClose: @escaping () -> Void) {
    self.box = box
    model = NoteModel(note: note, size: box.size)
    model.tone = tone
    model.display = display
    model.onClose = onClose
    panel = OverlayPanel(frame: Self.frame(of: box), interactive: false)
    // Under the island, the confirm row and the stages: a note never hides a question or the ring round its target,
    // even when the island grows after the note was placed.
    panel.level = Overlay.transcriptLevel
    panel.contentView = FirstMouseHostingView(rootView: NoteView(model: model))
  }

  static func frame(of box: CGRect) -> CGRect {
    box.insetBy(dx: -Tokens.ScreenNote.margin, dy: -Tokens.ScreenNote.margin)
  }

  func update(_ note: ScreenNote, box: CGRect, tone: NoteTone, display: DisplayOptions) {
    if model.note != note { model.note = note }
    if model.tone != tone { model.tone = tone }
    if model.display != display { model.display = display }
    guard box != self.box else { return }
    let resized = box.size != self.box.size
    self.box = box
    model.size = box.size
    // Sosia moving a note: it glides there (plan 25). A resized note changes in place, so its box never draws at one
    // size in a frame of another; with Reduce Motion it jumps too.
    guard !resized, !display.reduceMotion, panel.isVisible else {
      panel.setFrame(Self.frame(of: box), display: true)
      return
    }
    let panel = panel
    let frame = Self.frame(of: box)
    NSAnimationContext.runAnimationGroup { context in
      context.duration = Tokens.Time.glide
      context.timingFunction = Curves.easeOutTiming
      panel.animator().setFrame(frame, display: true)
    }
  }

  /// Takes clicks, and shows its close button, only when `open`.
  func setOpen(_ open: Bool) {
    if panel.ignoresMouseEvents == open { panel.ignoresMouseEvents = !open }
    if model.hovering != open { model.hovering = open }
  }

  /// Fades in over 200 ms.
  func show() {
    panel.alphaValue = 0
    panel.orderFrontRegardless()
    NSAnimationContext.runAnimationGroup { context in
      context.duration = Tokens.Time.markFade
      panel.animator().alphaValue = 1
    }
  }

  /// Fades out, then goes.
  func close() {
    setOpen(false)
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
