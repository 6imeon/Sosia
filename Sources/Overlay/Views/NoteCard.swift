import AppKit
import SwiftUI

/// The close button's state (plan 24).
@Observable
final class NoteCloseModel {
  /// The pointer is over the note and the note takes clicks: the button shows.
  var shown = false
  var light = false
  var reduceMotion = false
  var onClose: () -> Void = {}
}

/// A 22 pt round button at the card's corner. Hidden until the pointer is over the note, but always there for
/// VoiceOver.
struct NoteCloseButton: View {
  let model: NoteCloseModel
  private typealias Look = Tokens.ScreenNote
  /// Room for its shadow.
  static let margin: CGFloat = 8

  var body: some View {
    Button(action: model.onClose) {
      Image(systemName: "xmark")
        .font(.system(size: Look.closeIcon, weight: .bold))
        .foregroundStyle(Look.closeInk.color)
        .frame(width: Look.closeSize, height: Look.closeSize)
        .background(Circle().fill(Look.closeFill.color))
        .overlay(Circle().strokeBorder(RGBA(0xFFFFFF, alpha: model.light ? 0 : 0.25).color, lineWidth: 0.5))
        .shadow(color: RGBA(0x000000, alpha: 0.4).color, radius: 3, x: 0, y: 2)
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .opacity(model.shown ? 1 : 0)
    .animation(model.reduceMotion ? nil : Curves.easeOut(Tokens.Time.markFade), value: model.shown)
    .accessibilityLabel("Close note")
    .padding(Self.margin)
  }
}

/// A note that writes itself (plan 54; `docs/design/notes-card.html`, 2C "Lit edge"): the words come one at a time on
/// a solid card that grows to hold them, and a light runs round it until the last one is in.
///
/// Drawn with layers. A word is drawn once; after that the system's compositor fades and grows it, and turns the
/// light, so only the card's edges are moved here, and only while it grows. The overlay's frame clock calls `step`
/// until `isDone`; a finished note costs nothing.
final class NoteCard: NSView {
  private typealias Look = Tokens.ScreenNote

  /// What a card shows. Equal content draws the same.
  struct Content: Equatable {
    var note: ScreenNote
    /// The note's colours, from the screen behind it or the owner's.
    var look: NoteLook
    /// The widest its text may go on its screen.
    var room: CGFloat
    /// More words are coming.
    var isOpen: Bool
    /// It waits for an answer: a steady blue edge (plan 56).
    var asks = false
    var theme: Theme
    var display: DisplayOptions
  }

  private var content: Content?
  private var text: NoteText?
  /// A layer for each word laid out so far.
  private var layers: [CALayer] = []
  private(set) var shown = 0
  /// Its edge, as drawn now.
  var edge: CGFloat { line.borderWidth }
  /// The light runs round it.
  var isLit: Bool { light.isOn }
  private var pacer = NotePacer()
  private var width = NoteSpring(0)
  private var height = NoteSpring(0)

  private let card = CALayer()
  private let line = CALayer()
  private let light = NoteLight()
  private let words = CALayer()
  let close = NoteCloseModel()
  private let closeButton: NSView

  /// Every word shows and the card has stopped growing.
  private(set) var isDone = false
  /// The card as drawn now.
  var drawn: CGSize { card.frame.size }
  /// The card's size with the words laid out so far; it is on its way there.
  private(set) var box = CGSize.zero

  override init(frame: NSRect) {
    closeButton = FirstMouseHostingView(rootView: NoteCloseButton(model: close))
    super.init(frame: frame)
    wantsLayer = true
    without {
      card.cornerRadius = Look.radius
      card.cornerCurve = .continuous
      card.shadowColor = CGColor(gray: 0, alpha: 1)
      card.shadowOpacity = 0.32
      card.shadowOffset = CGSize(width: 0, height: 10)
      card.shadowRadius = 11
      line.cornerRadius = Look.radius
      line.cornerCurve = .continuous
      for layer in [light.layer, card, line, words] { self.layer?.addSublayer(layer) }
      isHidden = true
    }
    closeButton.frame.size = closeButton.fittingSize
    addSubview(closeButton)
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("not used") }

  override var isFlipped: Bool { true }

  // MARK: - What it shows

  /// Shows `new`. Words already up stay where they are; from the first that differs the note writes itself. A change
  /// of look alone, or a new size of the same words, shows at once.
  func show(_ new: Content) {
    let old = content
    guard new != old else { return }
    content = new
    close.light = new.look.tone == .light
    close.reduceMotion = new.display.reduceMotion
    setAccessibilityLabel("\(new.asks ? "Sosia asks" : "Sosia's note"): \(NoteText.spoken(new.note.text))")
    let next = NoteText(new.note, within: new.room)
    let before = text?.words ?? []
    text = next
    pacer.wordsChanged()
    var kept = 0
    while kept < min(before.count, next.words.count, layers.count), before[kept].isSame(as: next.words[kept]) {
      kept += 1
    }
    let recoloured = old?.look != new.look
    // The words up so far still read the same, but the note's size or font moved them: they stay up in their new
    // places, and the rest goes on.
    let moved =
      kept < shown && next.words.count >= shown && zip(before.prefix(shown), next.words).allSatisfy { $0.reads(as: $1) }
    without {
      paint(new)
      if moved {
        let up = shown
        drop(from: 0)
        lay(upTo: up)
        reveal(upTo: up, animated: false)
        pacer.move(to: up == next.words.count ? next.letters : max(pacer.shown, next.words[up - 1].start))
        return
      }
      if kept < shown, kept < next.words.count, before[kept].grows(into: next.words[kept]) {
        // More at the end of what is up: only its picture changes.
        draw(next.words[kept], on: layers[kept])
        kept += 1
      }
      if kept < shown { pacer.move(to: kept < next.words.count ? next.words[kept].start : next.letters) }
      if kept < layers.count { drop(from: kept) }
      if recoloured { redraw() }
    }
    let more = shown < next.words.count || new.isOpen
    if more, !new.display.reduceMotion, !next.words.isEmpty { light.start() }
    isDone = false
    // The first words show now, not at the next frame.
    step(dt: 0)
  }

  /// Moves the note on by `dt` seconds. Returns true when the card's box changed.
  @discardableResult
  func step(dt: Double) -> Bool {
    guard !isDone, let content, let text, !text.words.isEmpty else { return false }
    let still = content.display.reduceMotion
    // A long gap between frames, such as the first one, isn't time the words should jump by.
    let dt = min(dt, 0.1)
    pacer.step(dt: dt, ready: text.letters, ended: !content.isOpen)
    var laid = layers.count
    while laid < text.words.count, text.words[laid].start <= pacer.shown + NotePacer.lead { laid += 1 }
    var show = shown
    while show < laid, text.words[show].start <= pacer.shown { show += 1 }
    without { lay(upTo: laid) }
    let wanted = text.words[laid - 1].box
    let changed = wanted != box
    box = wanted
    (width.target, height.target) = (wanted.width, wanted.height)
    let opening = isHidden
    if opening || still {
      width.jump()
      height.jump()
    }
    let moving = !width.settled || !height.settled || changed || opening
    width.step(dt: dt)
    height.step(dt: dt)
    if moving { frameCard() }
    if opening { isHidden = false }
    // The very first word is there at once, with the card.
    reveal(upTo: show, animated: !(opening && shown == 0))
    if !content.isOpen, shown == text.words.count {
      light.stop()
      isDone = width.settled && height.settled
    }
    return changed
  }

  /// Shrinks towards its first word, as its panel fades: the reply goes back to the orb (plan 56).
  func shrink(over seconds: Double) {
    let corner = CGPoint(x: Look.margin + Tokens.Reply.landing.x, y: Look.margin + Tokens.Reply.landing.y)
    let small = CATransform3DTranslate(
      CATransform3DScale(CATransform3DMakeTranslation(corner.x, corner.y, 0), 0.2, 0.2, 1), -corner.x, -corner.y, 0)
    let shrink = CABasicAnimation(keyPath: "sublayerTransform")
    shrink.fromValue = CATransform3DIdentity
    shrink.toValue = small
    shrink.duration = seconds
    shrink.timingFunction = CAMediaTimingFunction(name: .easeIn)
    shrink.fillMode = .forwards
    shrink.isRemovedOnCompletion = false
    layer?.add(shrink, forKey: "shrink")
  }

  // MARK: - Drawing

  private var scale: CGFloat { window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2 }

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    without { redraw() }
  }

  private func ink(of word: NoteText.Word) -> RGBA {
    guard let content else { return Look.darkInk }
    // On the owner's own colours a dot is their words' colour.
    guard word.isDot, content.note.fill == nil, content.note.ink == nil else { return content.look.ink }
    return content.look.tone == .light ? Look.lightDot : Look.darkDot
  }

  private func paint(_ content: Content) {
    card.backgroundColor = content.look.fill.cgColor
    let light = content.look.tone == .light
    if content.asks {
      line.borderColor = (light ? Tokens.Reply.askLineOnLight : Tokens.Reply.askLine).cgColor
      line.borderWidth = Tokens.Reply.askLineWidth + (content.display.increaseContrast ? 1 : 0)
    } else if content.display.increaseContrast {
      line.borderColor = content.look.ink.opacity(0.4).cgColor
      line.borderWidth = 1
    } else {
      line.borderColor = RGBA(light ? 0x000000 : 0xFFFFFF, alpha: 0.1).cgColor
      line.borderWidth = 0.5
    }
    self.light.paint(content.theme, onLight: light)
  }

  private func drop(from index: Int) {
    layers[index...].forEach { $0.removeFromSuperlayer() }
    layers.removeSubrange(index...)
    shown = min(shown, index)
  }

  private func draw(_ word: NoteText.Word, on layer: CALayer) {
    guard let picture = NoteText.picture(of: word, ink: ink(of: word), scale: scale) else { return }
    layer.contents = picture.image
    layer.contentsScale = scale
    layer.bounds.size = picture.frame.size
    layer.position = CGPoint(x: picture.frame.midX, y: picture.frame.midY)
  }

  /// Draws every word again, in new colours or for a screen of another sharpness.
  private func redraw() {
    guard let text else { return }
    for (word, layer) in zip(text.words, layers) { draw(word, on: layer) }
  }

  private func lay(upTo count: Int) {
    guard let text else { return }
    for word in text.words[layers.count..<max(count, layers.count)] {
      let layer = CALayer()
      layer.opacity = 0
      draw(word, on: layer)
      words.addSublayer(layer)
      layers.append(layer)
    }
  }

  private func reveal(upTo count: Int, animated: Bool) {
    guard count > shown else { return }
    without {
      for layer in layers[shown..<count] {
        layer.opacity = 1
        guard animated else { continue }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.86
        let both = CAAnimationGroup()
        both.animations = content?.display.reduceMotion == true ? [fade] : [fade, grow]
        both.duration = Tokens.Time.markFade
        both.timingFunction = Curves.easeOutTiming
        layer.add(both, forKey: "in")
      }
    }
    shown = count
  }

  /// Puts the card, its line, its light and its close button round the box as it is now.
  private func frameCard() {
    let rect = CGRect(x: Look.margin, y: Look.margin, width: width.value, height: height.value)
    without {
      card.frame = rect
      card.shadowPath = CGPath(
        roundedRect: card.bounds, cornerWidth: min(Look.radius, rect.width / 2),
        cornerHeight: min(Look.radius, rect.height / 2), transform: nil)
      line.frame = rect
      words.frame = CGRect(origin: rect.origin, size: .zero)
      light.frame(round: rect)
    }
    let centre = CGPoint(x: rect.maxX - Look.closeInset, y: rect.minY + Look.closeInset)
    closeButton.setFrameOrigin(
      CGPoint(x: centre.x - closeButton.frame.width / 2, y: centre.y - closeButton.frame.height / 2))
  }
}

/// The light that runs round a note while Sosia writes it: a comet in the orb's colours, just outside the card, with a
/// soft glow. The compositor turns it, so it stays smooth whatever the app is doing.
final class NoteLight {
  private typealias Look = Tokens.ScreenNote

  let layer = CALayer()
  private let ring = CAGradientLayer()
  private let ringMask = CAShapeLayer()
  private let glow = CAGradientLayer()
  /// The glow's softness: wider and fainter strokes over one another, as a blur would cost far more.
  private let glowMask = CALayer()
  private let strokes: [CAShapeLayer]
  private static let glowWidths: [(width: CGFloat, alpha: CGFloat)] = [(5, 0.3), (9, 0.2), (14, 0.12), (20, 0.07)]
  static let spread: CGFloat = 12
  private let radius: CGFloat
  private static let turning = "turn"
  private(set) var isOn = false

  /// `radius`: the corners of what it runs round.
  init(radius: CGFloat = Tokens.ScreenNote.radius) {
    self.radius = radius
    strokes = Self.glowWidths.map { width, alpha in
      let stroke = CAShapeLayer()
      stroke.fillColor = nil
      stroke.strokeColor = CGColor(gray: 0, alpha: alpha)
      stroke.lineWidth = width
      return stroke
    }
    ringMask.fillColor = nil
    ringMask.strokeColor = CGColor(gray: 0, alpha: 1)
    ringMask.lineWidth = Look.ringWidth
    strokes.forEach(glowMask.addSublayer)
    for gradient in [glow, ring] {
      gradient.type = .conic
      gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
      gradient.endPoint = CGPoint(x: 0.5, y: 0)
      layer.addSublayer(gradient)
    }
    ring.mask = ringMask
    glow.mask = glowMask
    layer.opacity = 0
  }

  func paint(_ theme: Theme, onLight: Bool) {
    let clear = theme.glow.opacity(0).cgColor
    // The mockup's blues, from the orb's own colours: a deeper body, and a paler glow by the head.
    let body = theme.deep.opacity(0.35).over(theme.body).cgColor
    let pale = theme.light.opacity(0.6).over(theme.glow).cgColor
    let stops: [(at: Double, colour: CGColor)] =
      onLight
      ? [(0, clear), (0.38, clear), (0.58, theme.glow.cgColor), (0.8, body), (0.9, clear), (1, clear)]
      : [
        (0, clear), (0.38, clear), (0.6, body), (0.78, pale), (0.82, theme.light.cgColor),
        (0.9, clear), (1, clear),
      ]
    for gradient in [ring, glow] {
      gradient.locations = stops.map { NSNumber(value: $0.at) }
      gradient.colors = stops.map(\.colour)
    }
  }

  func frame(round card: CGRect) {
    layer.frame = card.insetBy(dx: -Self.spread, dy: -Self.spread)
    let inside = CGRect(origin: CGPoint(x: Self.spread, y: Self.spread), size: card.size)
    let path = outline(inside, out: Look.ringWidth / 2)
    ring.frame = layer.bounds
    glow.frame = layer.bounds
    ringMask.frame = layer.bounds
    ringMask.path = path
    glowMask.frame = layer.bounds
    for stroke in strokes {
      stroke.frame = layer.bounds
      stroke.path = path
    }
  }

  private func outline(_ rect: CGRect, out: CGFloat) -> CGPath {
    let rect = rect.insetBy(dx: -out, dy: -out)
    let radius = min(radius + out, rect.width / 2, rect.height / 2)
    return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
  }

  /// Turns it again if it should be on: the system drops a layer's endless animations while its window or view is
  /// away.
  func resume() {
    guard isOn else { return }
    isOn = false
    start()
  }

  func start() {
    guard !isOn else { return }
    isOn = true
    without {
      layer.removeAnimation(forKey: "fade")
      layer.opacity = 1
      // Round the clock in small steps: the point it turns through only gives the direction.
      let turn = CAKeyframeAnimation(keyPath: "endPoint")
      turn.values = (0...48).map { step in
        let angle = Double(step) / 48 * 2 * .pi
        return NSValue(point: NSPoint(x: 0.5 + 0.5 * sin(angle), y: 0.5 - 0.5 * cos(angle)))
      }
      turn.duration = Look.ringTurn
      turn.repeatCount = .infinity
      ring.add(turn, forKey: Self.turning)
      glow.add(turn, forKey: Self.turning)
    }
  }

  /// Fades, then stops turning.
  func stop() {
    guard isOn else { return }
    isOn = false
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = layer.presentation()?.opacity ?? 1
    fade.duration = Look.ringFade
    without {
      layer.opacity = 0
      layer.add(fade, forKey: "fade")
    }
    Task { [weak self] in
      try? await Task.sleep(for: .seconds(Look.ringFade))
      guard let self, !self.isOn else { return }
      self.ring.removeAnimation(forKey: Self.turning)
      self.glow.removeAnimation(forKey: Self.turning)
    }
  }
}
