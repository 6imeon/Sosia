import AppKit

/// How the words of a note or a writing look, when the owner asks for something other than the default (plan 27;
/// docs/research/note-styles.md §4–5). Nil means the mark's own default.
nonisolated public struct MarkTextStyle: Sendable, Equatable {
  /// A font: `system`, `rounded`, `serif`, `monospaced`, an installed family or a PostScript name. In a change,
  /// `FontChoice.ownFont` puts the mark's own font back.
  public var font: String?
  public var bold: Bool?
  public var italic: Bool?
  /// A size in points, in place of the size word.
  public var points: CGFloat?

  public init(font: String? = nil, bold: Bool? = nil, italic: Bool? = nil, points: CGFloat? = nil) {
    self.font = font
    self.bold = bold
    self.italic = italic
    self.points = points
  }

  /// No choices of its own.
  public var isDefault: Bool { self == MarkTextStyle() }

  /// This style with `change`'s choices on top. A change's `FontChoice.ownFont` clears the font.
  public func merged(with change: MarkTextStyle) -> MarkTextStyle {
    let newFont = change.font.map { $0 == FontChoice.ownFont ? nil : $0 } ?? font
    return MarkTextStyle(
      font: newFont, bold: change.bold ?? bold, italic: change.italic ?? italic, points: change.points ?? points)
  }

  /// "Georgia bold italic, 40 pt"; nil with nothing of its own.
  public var summary: String? {
    var words: [String] = []
    if let font { words.append(font) }
    if bold == true { words.append("bold") }
    if italic == true { words.append("italic") }
    var text = words.joined(separator: " ")
    if let points {
      text += (text.isEmpty ? "" : ", ") + "\(Int(points.rounded())) pt"
    }
    return text.isEmpty ? nil : text
  }
}

/// Finds fonts by name (docs/research/note-styles.md §4). Core Text's lists, which are safe from any thread.
nonisolated public enum FontChoice {
  /// The system's own designs, always there.
  static let designs: [String: NSFontDescriptor.SystemDesign] = [
    "system": .default, "rounded": .rounded, "serif": .serif, "monospaced": .monospaced, "mono": .monospaced,
  ]
  /// The smallest text that can be read at all.
  public static let smallest: CGFloat = 6
  /// The largest size taken: bigger can't be drawn on any screen, and a note steps down from here to fit.
  public static let largest: CGFloat = 10_000
  /// What the owner says for the mark's own font: "default", and the words that mean the same.
  public static let ownFontWords: Set<String> = ["default", "normal", "sosia"]
  /// The font name a change carries to put the mark's own font back.
  public static let ownFont = "default"

  /// The installed families' names.
  static func families() -> [String] {
    (CTFontManagerCopyAvailableFontFamilyNames() as? [String]) ?? []
  }

  /// The family or PostScript name as installed, matched without regard to case; a system design's own name; or
  /// nil when there is no such font.
  public static func installed(_ name: String) -> String? {
    let wanted = name.trimmingCharacters(in: .whitespaces)
    guard !wanted.isEmpty else { return nil }
    if designs[wanted.lowercased()] != nil { return wanted.lowercased() }
    if let family = families().first(where: { $0.caseInsensitiveCompare(wanted) == .orderedSame }) { return family }
    if let font = NSFont(name: wanted, size: 12), font.fontName.caseInsensitiveCompare(wanted) == .orderedSame {
      return font.fontName
    }
    return nil
  }

  /// Up to `limit` installed families whose names hold the name's first word, for "no such font".
  public static func alike(_ name: String, limit: Int = 5) -> [String] {
    let first = name.split(separator: " ").first.map(String.init) ?? name
    guard !first.isEmpty else { return [] }
    return Array(families().filter { $0.localizedCaseInsensitiveContains(first) }.prefix(limit))
  }

  /// The font for `style` at `size`. `weight` and `design` are the mark's defaults. The name is one `installed`
  /// gave (the tools resolve it once, as the font list is slow to read); a font or trait that can't be found
  /// falls back quietly.
  static func font(
    _ style: MarkTextStyle, size: CGFloat, weight: NSFont.Weight, design: NSFontDescriptor.SystemDesign = .default
  ) -> NSFont {
    let bold = style.bold ?? false
    let italic = style.italic ?? false
    let name = style.font.flatMap { $0 == ownFont ? nil : $0 }
    if let name, designs[name] == nil, let base = base(name, size: size) {
      var traits = base.fontDescriptor.symbolicTraits
      if bold { traits.insert(.bold) }
      if italic { traits.insert(.italic) }
      guard traits != base.fontDescriptor.symbolicTraits else { return base }
      return NSFont(descriptor: base.fontDescriptor.withSymbolicTraits(traits), size: size) ?? base
    }
    return system(
      size: size, weight: bold ? .bold : weight, design: name.flatMap { designs[$0] } ?? design, italic: italic)
  }

  /// Whether `name`, as `installed` gave it, has an italic, or a bold: a family without one draws upright, or
  /// regular.
  public static func has(_ trait: NSFontDescriptor.SymbolicTraits, in name: String) -> Bool {
    if designs[name] != nil { return true }
    guard let font = base(name, size: 12) else { return false }
    let styled = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(trait))
    return NSFont(descriptor: styled, size: 12)?.fontDescriptor.symbolicTraits.contains(trait) ?? false
  }

  /// An installed font by PostScript or family name; nil, not a stand-in, when there is none.
  private static func base(_ name: String, size: CGFloat) -> NSFont? {
    let font =
      NSFont(name: name, size: size)
      ?? NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: name]), size: size)
    guard let font else { return nil }
    let same = { (other: String?) in other?.caseInsensitiveCompare(name) == .orderedSame }
    return same(font.fontName) || same(font.familyName) ? font : nil
  }

  private static func system(
    size: CGFloat, weight: NSFont.Weight, design: NSFontDescriptor.SystemDesign, italic: Bool
  ) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    var descriptor = base.fontDescriptor.withDesign(design) ?? base.fontDescriptor
    if italic { descriptor = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.italic)) }
    return NSFont(descriptor: descriptor, size: size) ?? base
  }
}
