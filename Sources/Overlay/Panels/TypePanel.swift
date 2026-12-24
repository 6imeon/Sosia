import AppKit
import Safety

/// The field under the island for typing to Sosia (plan 69). It takes the keyboard without making Sosia the active app,
/// so the app in front keeps its focus and gets the keyboard back as soon as the words are sent. Its words are the
/// owner's: never log them.
final class TypePanel: NSPanel, NSTextViewDelegate {
  /// Return: the words, and the parts of them that were pasted or dropped in.
  var onSend: ((_ text: String, _ pasted: [String]) -> Void)?
  /// Esc, or the keyboard went elsewhere. The words so far, to be there next time.
  /// `byKey`: closed with Esc or its shortcut, so the owner is still here.
  var onClose: ((_ draft: Draft, _ byKey: Bool) -> Void)?

  struct Draft: Equatable {
    var text = ""
    var pasted: [String] = []
  }

  static let width: CGFloat = 380
  static let tallest: CGFloat = 132
  private static let inset = CGSize(width: 14, height: 11)

  private let field: TypeField
  private let scroll = NSScrollView()
  private var ended = false
  /// Where its top stays as it grows.
  private let top: CGPoint
  private let floor: CGFloat

  /// `top` is the middle of its upper edge; `visible` is the part of the screen it must stay in.
  init(top: CGPoint, visible: CGRect, draft: Draft, theme: Theme) {
    self.top = top
    floor = visible.minY + 8
    field = TypeField(frame: CGRect(x: 0, y: 0, width: Self.width - 2 * Self.inset.width, height: 20))
    super.init(
      contentRect: CGRect(x: 0, y: 0, width: Self.width, height: 42), styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    isFloatingPanel = true
    becomesKeyOnlyIfNeeded = false
    level = .screenSaver
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    backgroundColor = .clear
    isOpaque = false
    hasShadow = true
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    animationBehavior = .none
    sharingType = OverlayPanel.capturable ? .readOnly : .none
    appearance = NSAppearance(named: theme.isNight ? .darkAqua : .aqua)

    let back = NSView()
    back.wantsLayer = true
    back.layer?.cornerRadius = 15
    back.layer?.cornerCurve = .continuous
    back.layer?.backgroundColor = theme.window.opacity(0.97).nsColor.cgColor
    back.layer?.borderColor = theme.glassLine.nsColor.cgColor
    back.layer?.borderWidth = 0.5
    contentView = back

    field.setUp(ink: theme.ink.nsColor, draft: draft)
    field.delegate = self
    field.onReturn = { [weak self] in self?.send() }
    field.onEscape = { [weak self] in self?.end() }
    scroll.frame = field.frame
    scroll.documentView = field
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = false
    scroll.verticalScrollElasticity = .none
    back.addSubview(scroll)
    fit()
    initialFirstResponder = field
  }

  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }

  /// Sosia's own key presses never land here: they are for the app behind (SPEC §11).
  override func sendEvent(_ event: NSEvent) {
    if [.keyDown, .keyUp, .flagsChanged].contains(event.type), let cg = event.cgEvent, SyntheticMarker.isOurs(cg) {
      return
    }
    super.sendEvent(event)
  }

  /// Sosia has no Edit menu, which is where these come from in other apps.
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if let cg = event.cgEvent, SyntheticMarker.isOurs(cg) { return true }
    guard event.modifierFlags.intersection([.command, .option, .control]) == .command else {
      return super.performKeyEquivalent(with: event)
    }
    switch event.charactersIgnoringModifiers?.lowercased() {
    case "v": field.pasteAsPlainText(nil)
    case "c": field.copy(nil)
    case "x": field.cut(nil)
    case "a": field.selectAll(nil)
    case "z": event.modifierFlags.contains(.shift) ? field.undoManager?.redo() : field.undoManager?.undo()
    default: return super.performKeyEquivalent(with: event)
    }
    return true
  }

  override func resignKey() {
    super.resignKey()
    end(byKey: false)
  }

  func textDidChange(_: Notification) { fit() }

  private func send() {
    let text = field.string.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !ended, !text.isEmpty else { return }
    ended = true
    onSend?(text, field.pasted)
  }

  /// Closes it, keeping its words. Called once.
  func end(byKey: Bool = true) {
    guard !ended else { return }
    ended = true
    onClose?(Draft(text: field.string, pasted: field.pasted), byKey)
  }

  /// As tall as its words, up to `tallest`, growing downwards.
  private func fit() {
    let room = min(Self.tallest, max(42, top.y - floor))
    let height = min(room, (field.wordsHeight + 2 * Self.inset.height).rounded(.up))
    setFrame(
      CGRect(x: (top.x - Self.width / 2).rounded(), y: top.y - height, width: Self.width, height: height), display: true
    )
    scroll.frame = CGRect(origin: .zero, size: frame.size).insetBy(dx: Self.inset.width, dy: Self.inset.height)
    field.scrollRangeToVisible(field.selectedRange())
  }
}

/// The words being typed. What is pasted or dropped in is noted: it isn't the owner's own words (SPEC §11).
final class TypeField: NSTextView {
  var onReturn: (() -> Void)?
  var onEscape: (() -> Void)?
  private(set) var pasted: [String] = []
  static let placeholder = "Type to Sosia"
  private static let face = NSFont.systemFont(ofSize: 14)

  func setUp(ink: NSColor, draft: TypePanel.Draft) {
    isRichText = false
    drawsBackground = false
    allowsUndo = true
    font = Self.face
    textColor = ink
    insertionPointColor = ink
    textContainerInset = .zero
    textContainer?.lineFragmentPadding = 0
    // As long as the words are: it shows them all, or scrolls.
    isVerticallyResizable = true
    maxSize = CGSize(width: frame.width, height: .greatestFiniteMagnitude)
    // Its width never changes, whatever the scroll view is given on the way.
    textContainer?.widthTracksTextView = false
    textContainer?.size = CGSize(width: frame.width, height: .greatestFiniteMagnitude)
    isAutomaticQuoteSubstitutionEnabled = false
    isAutomaticDashSubstitutionEnabled = false
    string = draft.text
    pasted = draft.pasted
    setSelectedRange(NSRange(location: (string as NSString).length, length: 0))
    setAccessibilityLabel(Self.placeholder)
  }

  var wordsHeight: CGFloat {
    guard let layoutManager, let textContainer else { return 20 }
    layoutManager.ensureLayout(for: textContainer)
    return max(20, layoutManager.usedRect(for: textContainer).height)
  }

  /// Return sends and Esc closes. ⇧Return or ⌥Return starts a new line. An input method choosing a word gets its own
  /// Return first.
  override func doCommand(by selector: Selector) {
    switch selector {
    case #selector(insertNewline(_:)):
      if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
        insertNewlineIgnoringFieldEditor(nil)
      } else {
        onReturn?()
      }
    case #selector(cancelOperation(_:)): onEscape?()
    default: super.doCommand(by: selector)
    }
  }

  /// Every way in for text that wasn't typed: paste, drop and services.
  override func readSelection(from board: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
    if let text = board.string(forType: .string), !text.isEmpty { pasted.append(text) }
    return super.readSelection(from: board, type: type)
  }

  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
    guard string.isEmpty, let textColor else { return }
    (Self.placeholder as NSString).draw(
      at: .zero, withAttributes: [.font: Self.face, .foregroundColor: textColor.withAlphaComponent(0.45)])
  }
}
