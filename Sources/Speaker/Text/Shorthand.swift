import Foundation

/// The short ways of writing that a voice reads wrongly, written out: keys ("Esc", "⌘⇧S", "Ctrl+C"), a menu's path
/// ("File > Save"), dotted initials ("U.K."), and units and abbreviations Spark's rules don't cover. Sosia's own, run
/// by `Speakable` ahead of Spark's rules, which would read "Ctrl+C" as a sum and "1080p" as pence
/// (docs/research/custom-voice.md). Only the voice sees this; the text on screen stays as written.
enum Shorthand {
  static func expand(_ text: String) -> String {
    initials(abbreviations(units(menus(keys(text)))))
  }

  // MARK: - Keys

  private static let keySymbols: [String: String] = [
    "⌘": "Command", "⇧": "Shift", "⌥": "Option", "⌃": "Control", "⎋": "Escape", "↩": "Return", "↩︎": "Return",
    "⏎": "Return", "↵": "Return", "⌤": "Enter", "⌫": "Delete", "⌦": "Forward Delete", "⇥": "Tab", "⇪": "Caps Lock",
    "␣": "Space", "⇞": "Page Up", "⇟": "Page Down",
  ]

  private static let keyNames: [String: String] = [
    "esc": "Escape", "ctrl": "Control", "cmd": "Command", "opt": "Option", "del": "Delete", "ins": "Insert",
    "fn": "Function", "pgup": "Page Up", "pgdn": "Page Down", "pgdown": "Page Down", "prtscn": "Print Screen",
    "prtsc": "Print Screen", "bksp": "Backspace",
  ]

  private static let arrows: [String: String] = ["←": "Left", "→": "Right", "↑": "Up", "↓": "Down"]

  /// The keys that are punctuation, as they are said: "⌘," is "Command comma".
  private static let marks: [String: String] = [
    ",": "comma", ".": "full stop", "/": "slash", "\\": "backslash", ";": "semicolon", "'": "apostrophe",
    "[": "left bracket", "]": "right bracket", "=": "equals", "-": "minus", "+": "plus", "?": "question mark",
  ]

  private static func keys(_ text: String) -> String {
    // The mark first, while what joins it to its key is still there: "hold Command, then click" has no such join.
    var text = markKey.replace(text) { m in "\(m.group(1)) \(marks[m.group(2)] ?? m.group(2))" }
    text = keySymbol.replace(text) { m in " \(keySymbols[m.value] ?? m.value) " }
    for pattern in [keyName, riskyKeyName] {
      text = pattern.replace(text) { m in keyNames[m.value.lowercased()] ?? m.value }
    }
    text = keyJoin.replace(text, " ")
    text = arrowKey.replace(text) { m in " " + (arrows[m.group(1)] ?? "") + (m.took(2) ? "" : " Arrow") + " " }
    text = rise.replace(text) { m in m.value == "↑" ? " up " : " down " }
    return spaces.replace(text, " ")
  }

  private static let modifiers = "Command|Control|Option|Shift|Alt|Function|Windows"

  private static let markKey = Pattern(
    #"(?<!\bhold\s)((?:[⌘⌥⌃⇧]|\b(?:Cmd|Ctrl|Opt|Alt|Command|Control|Option|Shift)[+‑-])\s?)([,./\\;'\[\]=+?-])(?=[\s),.;:!?"”]|$)(?!\s(?:(?:then|and|or|while|click|drag|tap|press|select|"#
      + modifiers + #")\b|[⌘⌥⌃⇧]))(?!(?<=\s\+)\s\S)(?<![.?]$)"#,
    ignoreCase: true)
  private static let keySymbol = Pattern("[" + "⌘⇧⌥⌃⎋↩⏎↵⌤⌫⌦⇥⇪␣⇞⇟" + "]\u{FE0E}?")
  /// Never anything but a key; "cmd.exe" is a program.
  private static let keyName = Pattern(
    #"(?<![\w.])(?:esc|ctrl|cmd|pgup|pgdn|pgdown|prtscn?|bksp)\b(?!\.\w)"#, ignoreCase: true)
  /// Words or names of their own ("opt in", "Costa del Sol") ("plug-ins") unless joined to a key or asked to be pressed.
  private static let riskyKeyName = Pattern(
    #"\b(?:opt|del|ins|fn)\b(?=\+\w|[‑-](?:"# + modifiers + #"|Escape|Delete|\p{L}|F\d+)\b|\skey\b)"#
      + #"|(?<=\w\+|\b(?:"# + modifiers
      + #")[‑-])(?:opt|del|ins|fn)\b|(?<=\b(?:press|hit|hold|tap|Command|Control|Shift|Alt|Option)\s)(?:opt|del|ins|fn)\b(?!-)"#,
    ignoreCase: true)
  /// What joins the keys of a shortcut: "Command+Shift+S", "Control-C", "Option + Tab".
  private static let keyJoin = Pattern(#"(?<=\b(?:"# + modifiers + #"))(?:\s*\+\s*|\s?[‑-])(?=\w|[←→↑↓])"#)
  /// An arrow that is a key: after a key or a word for pressing, or before "key" or "arrow".
  private static let arrowKey = Pattern(
    #"(?:(?<=\b(?:press|hit|hold|tap|use|with|the|"# + modifiers
      + #")\s{0,2})|(?<=[←→↑↓](?:,\s|\s(?:or|and)\s|/|\s))|(?=[←→↑↓]\s?(?:key|arrow)))([←→↑↓])(?=(\s?arrow)?)"#,
    ignoreCase: true)
  private static let rise = Pattern("[↑↓]")

  // MARK: - Menus

  /// "File > Save" and "File → Save" with a pause between; "a > b" is left to be read as a comparison.
  private static func menus(_ text: String) -> String {
    leftover.replace(path.replace(arrow.replace(text, ", "), "$1, "), " ")
  }

  private static let arrow = Pattern(#"\s*(?:[→⇒⟶]|(?<=\s)[-=]>(?=\s))\s*"#)
  private static let path = Pattern(#"(\p{L}{2}["'”’)…]?|\.{3})\s*[>›▸▶]\s*(?=["'“‘]?i?\p{Lu}\p{L})"#)
  private static let leftover = Pattern(#"\s*[←↔⇐]\s*"#)

  // MARK: - Units

  /// The minutes and hours are Spark's too, but it leaves the stop of "30 min.".
  private static let unitNames: [String: (one: String, many: String)] = [
    "cm": ("centimetre", "centimetres"), "mm": ("millimetre", "millimetres"), "ml": ("millilitre", "millilitres"),
    "g": ("gram", "grams"), "ft": ("foot", "feet"), "lb": ("pound", "pounds"), "lbs": ("pound", "pounds"),
    "oz": ("ounce", "ounces"), "tbsp": ("tablespoon", "tablespoons"), "tsp": ("teaspoon", "teaspoons"),
    "KB": ("kilobyte", "kilobytes"), "kB": ("kilobyte", "kilobytes"), "Hz": ("hertz", "hertz"),
    "kHz": ("kilohertz", "kilohertz"), "MHz": ("megahertz", "megahertz"), "GHz": ("gigahertz", "gigahertz"),
    "ms": ("millisecond", "milliseconds"), "fps": ("frame per second", "frames per second"),
    "px": ("pixel", "pixels"), "dB": ("decibel", "decibels"), "Mbps": ("megabit per second", "megabits per second"),
    "Gbps": ("gigabit per second", "gigabits per second"), "min": ("minute", "minutes"),
    "mins": ("minute", "minutes"), "hr": ("hour", "hours"), "hrs": ("hour", "hours"),
  ]

  private static func units(_ text: String) -> String {
    let text = inches.replace(feet.replace(text, "$1 foot $2"), "$1 inch")
    let sized = resolution.replace(text) { m in
      guard let lines = NumberWords.parseInt(m.group(1)) else { return m.value }
      let (hundreds, rest) = (UInt64(lines / 100), UInt64(lines % 100))
      return "\(NumberWords.cardinal(hundreds)) \(NumberWords.cardinal(rest)) P"
    }
    let described = describing.replace(sized) { m in
      unitNames[m.group(2)].map { "\(m.group(1)) \($0.one)" } ?? m.value
    }
    return unit.replace(described) { m in
      guard let names = unitNames[m.group(2)] else { return m.value }
      let single = m.group(1) == "1" || m.group(1).contains("/")
      return "\(m.group(1)) \(single ? names.one : names.many)" + (m.took(3) ? keptStop(m, beforeAnyCapital: true) : "")
    }
  }

  /// Someone's height: 6'2".
  private static let feet = Pattern(#"(?<![\w.])(\d)\s?['’′]\s?(\d{1,2})\s?["”″]"#)
  /// A screen's size. Before any other word, the mark may only close a quotation.
  private static let inches = Pattern(
    #"(?<![\w.])(\d{1,3}(?:\.\d+)?)["”″](?=[\s-](?:screen|display|monitor|laptop|tablet|TV|telly|MacBook|iPad|iMac)s?\b)"#
  )
  /// The heights a screen or a video is sold by. Any other number and "p" is pence.
  private static let resolution = Pattern(#"(?<![\w.,£$€])(240|360|480|720|1080|1440|2160)p\b"#)
  /// An amount with its unit, but not money: "a £10 min spend". "g" only from 10 up: "5g" is as likely the network.
  private static let amount =
    #"(?<![\w.,/£$€])((?:\d+/)?\d[\d,]*(?:\.\d+)?)\s?(cm|mm|ml|(?<=\d\d\s?)g|ft|lbs?|oz|tbsp|tsp|[Kk]B|[kMG]?Hz|ms|fps|px|dB|[MG]bps|mins?|hrs?)"#
  /// "A 5 ft fence" is "a five foot fence".
  private static let describing = Pattern(
    #"(?<=\b[Aa]n?\s)"# + amount + #"(?=\s(?!(?:of|and|or|to|in|by|per|for|from|at|is|was)\b)\p{Ll})"#)
  private static let unit = Pattern(
    amount + #"\b(\.)?(?![\w/])"#
  )

  // MARK: - Abbreviations

  /// One added here usually needs adding to `ReplyChunker`'s lists too, or its stop ends the sentence.
  private static let words: [String: String] = [
    "ltd": "Limited", "fig": "figure", "figs": "figures", "p": "page", "pp": "pages", "est": "estimated",
    "max": "maximum", "min": "minimum", "eg": "for example", "ie": "that is", "ave": "Avenue", "rd": "Road",
    "st": "Street", "vol": "volume", "dept": "department", "inc": "Inc", "corp": "Corporation", "co": "Company",
    "jr": "Junior", "sr": "Senior", "mt": "Mount", "gen": "General", "capt": "Captain", "sgt": "Sergeant",
    "lt": "Lieutenant", "rev": "Reverend",
  ]

  private static func abbreviations(_ text: String) -> String {
    let text = street.replace(text) { m in
      // "See St. James": a name after it makes it a saint, which Phonon knows.
      let after = m.index + m.length
      if nextIsCapital(m.source, after) && !SentenceStart.isNext(m.source, after) { return m.value }
      return (words[m.group(1).lowercased()] ?? m.value) + keptStop(m)
    }
    return short.replace(text) { m in
      let written = [1, 2, 3, 4, 5, 6].map(m.group).first { !$0.isEmpty } ?? ""
      guard var said = words[written.lowercased()] else { return m.value }
      if let first = written.utf16.first, Chars.isUpper(first) { said = said.prefix(1).uppercased() + said.dropFirst() }
      if m.took(2) && written.lowercased() == "est" && year.isMatch(m.source.substring(from: m.index + m.length)) {
        said = written == "Est" ? "Established" : "established"
      }
      // "p.12": the number needs its space.
      if m.took(2) { return said + " " }
      return said + (m.value.hasSuffix(".") ? keptStop(m, beforeAnyCapital: written.lowercased() == "ltd") : "")
    }
  }

  private static let street = Pattern(#"(?<=\p{Lu}\p{Ll}{1,30}\s)(St|Ave|Rd)\."#)
  /// Each only where it can be nothing else: "p. 12", "Est. 1990", "max. size", "eg" and "ie" in lower case, "Apple
  /// Inc." and "Mt. Everest".
  private static let short = Pattern(
    #"\b(?:([Ll]td|[Dd]ept(?=\.))\b\.?|([Ff]igs?|pp?|[Ee]st|[Vv]ol)\.\s?(?=\d)|([Mm]ax|[Mm]in)\.(?=\s\p{Ll})|(?<!\.)(eg|ie)\b(?![.\w-])"#
      + #"|(?<=(?:\p{Lu}[\p{L}&]{0,30},?|&|\band)\s)(Inc|Corp|Co|Jr|Sr)\.|(Mt|Gen|Capt|Sgt|Lt|Rev)\.(?=\s\p{Lu}))"#)

  private static let year = Pattern(#"^(?:1\d|20)\d\d\b(?!,\d)"#)

  // MARK: - Initials

  /// "U.K." as "UK", which a voice spells by itself: with its stops, Phonon says "U K tee zin".
  private static func initials(_ text: String) -> String {
    dotted.replace(text) { m in
      m.value.replacing(".", with: "") + (m.value.hasSuffix(".") ? keptStop(m) : "")
    }
  }

  /// Not "9 A.M.", which the rules for times read.
  private static let dotted = Pattern(
    #"(?<![\w.])(?![AP]\.M\b)(?:(?:\p{Lu}\.){2,}|\p{Lu}(?:\.\p{Lu})+\b|Ph\.D\b\.?)(?!\w)"#)

  // MARK: - Shared

  /// The full stop a rule took, if it also ended the sentence. Stricter than Spark's of the same name in `Speakable`,
  /// which any capital satisfies: "the U.K. Government" goes on. After a unit or "Ltd." a capital is enough.
  private static func keptStop(_ m: Match, beforeAnyCapital: Bool = false) -> String {
    let end = m.index + m.length
    let ends = isAtEnd(m.source, end) || SentenceStart.isNext(m.source, end)
    return ends || (beforeAnyCapital && nextIsCapital(m.source, end)) ? "." : ""
  }

  private static func isAtEnd(_ text: NSString, _ index: Int) -> Bool {
    (index..<text.length).allSatisfy { !Chars.isLetterOrDigit(text.character(at: $0)) }
      && !(index..<text.length).contains {
        [Chars.fullStop, Chars.of("?"), Chars.of("!")].contains(text.character(at: $0))
      }
  }

  private static func nextIsCapital(_ text: NSString, _ index: Int) -> Bool {
    var next = index
    while next < text.length && Chars.isWhiteSpace(text.character(at: next)) { next += 1 }
    return next < text.length && Chars.isUpper(text.character(at: next))
  }

  private static let spaces = Pattern(#"[ \t]{2,}"#)
}

/// Whether a new sentence starts after a full stop that may only end an abbreviation. A capital isn't enough: "the U.S.
/// Senate" goes on, and "in the U.S. The Senate" doesn't. So it is one of the words that open sentences. "Open" isn't here, for
/// "the U.S. Open".
enum SentenceStart {
  static let words: Set<String> = [
    "The", "A", "An", "This", "That", "These", "Those", "It", "It's", "I", "I'm", "I've", "I'll", "He", "She", "We",
    "You", "They", "There", "Here", "What", "When", "Where", "Who", "Why", "How", "If", "But", "And", "So", "Or", "In",
    "On", "At", "For", "To", "From", "With", "As", "By", "Is", "Are", "Was", "Were", "Do", "Does", "Did", "Can",
    "Could", "Would", "Should", "Shall", "Will", "Then", "Now", "Its", "His", "Her", "My", "Your", "Our", "Their",
    "Not", "No", "Yes", "Want", "Let", "Let's", "Next", "After", "Before", "Also", "However", "Both", "All", "Some",
    "Most", "Many", "One", "Two", "Press", "Click", "Say", "Tell", "That's", "There's", "Which", "While",
    "Please", "Unfortunately", "Last", "Just", "Once", "Try", "Use", "Choose", "Since", "Because", "Although", "Though",
    "Until", "Unless", "Go", "Type", "Check", "Make", "Have", "Has", "Sorry", "Sure", "Still", "Another", "Each",
    "Every", "Any", "Finally", "Today", "Tomorrow", "Yesterday", "Perhaps", "Maybe", "Meanwhile", "Instead",
    "Otherwise", "During", "About", "Even", "Only", "Here's", "What's", "You're", "We're", "They're", "You'll", "We'll",
    "You've", "We've", "He's", "She's", "Don't", "Doesn't", "Isn't", "Can't", "Won't", "Nothing", "Everything",
    "Everyone", "Select", "Hold", "Drag", "Send", "Remember", "Thanks",
  ]

  static func isNext(_ text: NSString, _ index: Int) -> Bool {
    isNext((index..<text.length).lazy.map { text.character(at: $0) })
  }

  /// `text` is what follows the stop.
  static func isNext(_ text: some Sequence<Unit>) -> Bool {
    var (word, started): ([Unit], Bool) = ([], false)
    for unit in text {
      if Chars.isWhiteSpace(unit) {
        if started && !word.isEmpty { break }
        started = true
      } else if !started {
        // Not a space straight after the stop: a closing quote or bracket, or "U.K.'s".
        return false
      } else if Chars.isLetter(unit) {
        word.append(unit)
      } else if !word.isEmpty && [Chars.of("'"), 0x2019].contains(unit) {
        word.append(Chars.of("'"))
      } else if !word.isEmpty {
        break
      }
      if word.count > 14 { return false }
    }
    return words.contains(word.string)
  }
}
