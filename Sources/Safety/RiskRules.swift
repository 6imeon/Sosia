import Foundation

/// The deterministic half of the confirm gate (SPEC §11; docs/research/eyes-hands-safety.md §7.2). Pure: the same
/// action and context always give the same verdict. The model's own `ask_confirm` is the other half; either one
/// stops the action.
public enum RiskRules {
  public static func evaluate(_ action: ProposedAction, _ context: SafetyContext) -> RiskVerdict {
    // A sequence is as strict as its strictest key: any block blocks, else the first key that asks.
    if case .keys(let chords) = action.kind {
      guard !chords.isEmpty else { return .block(reason: "bad_args: no keys to press") }
      if let reason = notAMove(chords, in: action.target) { return .block(reason: reason) }
      let verdicts = chords.map {
        evaluate(ProposedAction(.key($0), target: action.target, because: action.because), context)
      }
      if let blocked = verdicts.first(where: { if case .block = $0 { true } else { false } }) { return blocked }
      return verdicts.first { $0 != .allow } ?? .allow
    }
    let target = action.target
    let place = target.appName.map { " in \($0)" } ?? ""

    // Looking only, while the turn might still change (SPEC §9.1).
    guard context.turnConfirmed else { return .block(reason: "turn_not_final: wait until the user has finished") }
    var touched = [target]
    if case .drag(let to) = action.kind { touched.append(to) }
    for facts in touched {
      if facts.isOwnApp { return .block(reason: "That is Sosia's own control; only the user can use it.") }
      if let bundle = facts.bundleID, context.excluded.contains(bundle) {
        return .block(reason: "Sosia doesn't act in \(facts.appName ?? bundle). Hand this step to the user.")
      }
    }
    if let blocked = secrets(action, context) { return .block(reason: blocked) }

    switch action.kind {
    case .scroll:
      return .allow
    case .media(_, let start):
      // Music can be paused again: only a reason from the screen asks first, or something to play that is on the
      // screen and that the user didn't say.
      if action.because == .screen {
        return .confirm(summary: describe(action), button: button(action), reason: "the reason came from the screen")
      }
      if let start, Provenance.onScreenOnly(start, context) {
        return .confirm(
          summary: describe(action), button: button(action), reason: "it is on the screen but you didn't say it")
      }
      return .allow
    case .open(let app, let url):
      if let url { return open(url: url, app: app, because: action.because, context: context) }
      return action.because == .screen
        ? .confirm(summary: "Open \(app ?? "the app")", button: "Open", reason: "the reason came from the screen")
        : .allow
    default:
      break
    }

    let summary = describe(action)
    if action.because == .screen {
      return .confirm(summary: summary, button: button(action), reason: "the reason came from the screen")
    }
    if let bundle = target.bundleID, RiskTables.settingsApps.contains(bundle), changesSetting(action) {
      return .confirm(summary: summary, button: button(action), reason: "it changes a setting")
    }
    if action.kind.activates, let word = riskyWord(in: target) {
      return .confirm(summary: summary, button: buttonTitle(target, word), reason: "\(word) can't be undone")
    }

    switch action.kind {
    case .element("confirm") where target.isTextEntry:
      // AXConfirm on a field is Return.
      if let reason = returnRisk(target) {
        return .confirm(summary: "Press Return\(place)", button: returnButton(target), reason: reason)
      }
    case .menu(let path):
      if let last = path.last, let word = riskyWord(in: [last]) {
        return .confirm(summary: summary, button: last, reason: "\(word) can't be undone")
      }
    case .drag(let to):
      if let word = riskyWord(in: target) ?? riskyWord(in: to) {
        return .confirm(summary: summary, button: "Drag", reason: "\(word) can't be undone")
      }
    case .key(let chord):
      if let name = RiskTables.keys[chord] {
        return .confirm(summary: "Press \(chord)\(place)", button: name, reason: "that shortcut can't be undone")
      }
      if chord.isReturn, !chord.modifiers.isDisjoint(with: [.cmd, .ctrl, .alt]) {
        return .confirm(
          summary: "Press \(chord)\(place)", button: "Send", reason: "Return with a modifier often sends or submits")
      }
      if ["delete", "forwarddelete"].contains(chord.key), chord.modifiers.contains(.cmd) {
        return .confirm(summary: "Press \(chord)\(place)", button: "Delete", reason: "that shortcut deletes")
      }
      if chord.isReturn, let reason = returnRisk(target) {
        return .confirm(summary: "Press Return\(place)", button: returnButton(target), reason: reason)
      }
    case .type(let text), .setValue(let text):
      if text.contains("\n") || text.contains("\r"), let reason = returnRisk(target) {
        return .confirm(summary: summary, button: returnButton(target), reason: reason)
      }
      if let found = Provenance.fromScreen(text, context) {
        return .confirm(summary: summary, button: "Type", reason: "\(found) is on the screen but you didn't say it")
      }
    case .diagram(let labels):
      if let found = Provenance.fromScreen(labels, context) {
        return .confirm(summary: summary, button: "Draw", reason: "\(found) is on the screen but you didn't say it")
      }
    default:
      break
    }
    return .allow
  }

  /// Keys a sequence may hold (plan 16's review). A sequence is judged once, against the element in focus before it
  /// starts, so it may hold only keys that can't move focus, switch app or enter text: arrows and page keys
  /// anywhere, and single characters or space (with shift at most) outside a text field. Anything else goes on
  /// its own, so each key is judged where it lands.
  static func notAMove(_ chords: [KeyChord], in target: TargetFacts) -> String? {
    let moves: Set<String> = ["up", "down", "left", "right", "pageup", "pagedown", "home", "end"]
    let typing = target.isTextEntry || target.isSecure
    for chord in chords {
      let plain = chord.modifiers.isSubset(of: [.shift])
      let character = chord.key.count == 1 || chord.key == "space"
      if plain, moves.contains(chord.key) || (character && !typing) { continue }
      return "one_at_a_time: \(chord) can't go in a sequence here; a sequence holds only moves (arrows, page keys, "
        + "and letters or space outside a text field). Send it on its own with keys, or type text with type"
    }
    return nil
  }

  /// Whether pressing the element would ask first; shown as `risk` on its snapshot line.
  public static func wouldConfirmPress(_ target: TargetFacts) -> Bool {
    evaluate(ProposedAction(.element(verb: "press"), target: target, because: .user), SafetyContext()) != .allow
  }

  /// The confirm row's words for a step: what it does, and where.
  public static func describe(_ action: ProposedAction) -> String {
    summary(action) + (action.target.appName.map { " in \($0)" } ?? "")
  }

  // MARK: - Block rules

  private static func secrets(_ action: ProposedAction, _ context: SafetyContext) -> String? {
    let handOver = "Hand this step to the user."
    switch action.kind {
    case .type(let text), .setValue(let text), .diagram(let text):
      if action.target.isSecure { return "That is a password field. \(handOver)" }
      if context.secureInputOn { return "A password field has the keyboard. \(handOver)" }
      if looksLikeCard(text) { return "That looks like a card number. \(handOver)" }
      if isCodeField(action.target), looksLikeCode(text) { return "That looks like a security code. \(handOver)" }
    case .key(let chord):
      // In a password field, only moving out of it.
      if action.target.isSecure, !isNavigation(chord) { return "That is a password field. \(handOver)" }
      // Some password field has the keyboard: no key that types or pastes into it.
      if context.secureInputOn, entersText(chord) { return "A password field has the keyboard. \(handOver)" }
    default:
      break
    }
    return nil
  }

  /// A card number anywhere in the text: 13 to 19 digits in a row, in groups split by spaces, dashes, dots or
  /// slashes, that pass the Luhn check.
  static func looksLikeCard(_ text: String) -> Bool {
    let separators: Set<Character> = [" ", "-", ".", "/"]
    var runs: [[String]] = []
    var groups: [String] = []
    var group = ""
    func endGroup() {
      if !group.isEmpty { groups.append(group) }
      group = ""
    }
    for character in text {
      if character.isASCIIDigit {
        group.append(character)
      } else if separators.contains(character) {
        endGroup()
      } else {
        endGroup()
        if !groups.isEmpty { runs.append(groups) }
        groups = []
      }
    }
    endGroup()
    if !groups.isEmpty { runs.append(groups) }
    for run in runs {
      for start in run.indices {
        var digits = ""
        for group in run[start...] {
          digits += group
          if digits.count > 19 { break }
          if digits.count >= 13, luhn(digits) { return true }
        }
      }
    }
    return false
  }

  static func luhn(_ digits: String) -> Bool {
    var sum = 0
    for (index, character) in digits.reversed().enumerated() {
      guard var digit = character.wholeNumberValue else { return false }
      if index % 2 == 1 {
        digit *= 2
        if digit > 9 { digit -= 9 }
      }
      sum += digit
    }
    return sum % 10 == 0
  }

  private static func looksLikeCode(_ text: String) -> Bool {
    let stripped = text.filter { !" -".contains($0) }
    return (3...8).contains(stripped.count) && stripped.allSatisfy(\.isASCIIDigit)
  }

  private static func isCodeField(_ target: TargetFacts) -> Bool {
    !Set(target.names.flatMap(words)).isDisjoint(with: RiskTables.codeFieldWords)
  }

  private static func isNavigation(_ chord: KeyChord) -> Bool {
    ["tab", "left", "right", "up", "down", "home", "end", "pageup", "pagedown", "escape"].contains(chord.key)
  }

  /// A key that would put text into the focused field: a plain key, or a paste.
  private static func entersText(_ chord: KeyChord) -> Bool {
    if chord.key == "v", chord.modifiers.contains(.cmd) { return true }
    return chord.modifiers.isDisjoint(with: [.cmd, .ctrl]) && !isNavigation(chord)
  }

  // MARK: - Confirm rules

  private static func open(url text: String, app: String?, because: Provenance, context: SafetyContext) -> RiskVerdict {
    let summary = "Open \(text)"
    guard let url = URL(string: text), let scheme = url.scheme?.lowercased() else {
      return .confirm(summary: summary, button: "Open", reason: "the address isn't a plain web address")
    }
    if scheme == "file" {
      if RiskTables.runnableExtensions.contains(url.pathExtension.lowercased()) {
        return .block(reason: "Opening that file would run or install something. Hand this step to the user.")
      }
      return .confirm(summary: summary, button: "Open", reason: "it opens a file")
    }
    if !RiskTables.safeSchemes.contains(scheme) {
      return .confirm(summary: summary, button: "Open", reason: "it opens another app's link")
    }
    if because == .screen {
      return .confirm(summary: summary, button: "Open", reason: "the reason came from the screen")
    }
    if let found = Provenance.fromScreen(text, context) {
      return .confirm(summary: summary, button: "Open", reason: "\(found) is on the screen but you didn't say it")
    }
    return .allow
  }

  private static func changesSetting(_ action: ProposedAction) -> Bool {
    switch action.kind {
    case .element(let verb):
      return ActionKind.changing.contains(verb) && RiskTables.settingRoles.contains(action.target.role ?? "")
    case .click:
      return RiskTables.settingRoles.contains(action.target.role ?? "")
    case .setValue, .type, .key, .keys, .drag:
      return true
    case .menu, .open, .scroll, .media, .diagram:
      return false
    }
  }

  /// Why Return would do something irreversible here, if it would.
  private static func returnRisk(_ target: TargetFacts) -> String? {
    let bundle = target.bundleID ?? ""
    if RiskTables.terminals.contains(bundle) { return "Return runs a command" }
    if RiskTables.terminalPanels.contains(bundle), words(target.label).contains("terminal") {
      return "Return runs a command"
    }
    if target.isTextEntry {
      if RiskTables.returnSends.contains(bundle) { return "Return sends the message" }
      if words(target.label).contains("message") { return "Return may send the message" }
      // A web form's field: Return submits it. Search and address fields only go somewhere.
      if RiskTables.browsers.contains(bundle), !isSearchOrAddress(target) { return "Return may submit the form" }
    }
    if let label = target.defaultButtonLabel, let word = riskyWord(in: [label]) {
      return "Return presses \(label) (\(word))"
    }
    return nil
  }

  private static func isSearchOrAddress(_ target: TargetFacts) -> Bool {
    if target.role == "AXSearchField" || target.subrole == "AXSearchField" { return true }
    return !Set(target.names.flatMap(words)).isDisjoint(with: ["search", "address", "url", "find", "omnibox"])
  }

  private static func returnButton(_ target: TargetFacts) -> String {
    if let label = target.defaultButtonLabel, riskyWord(in: [label]) != nil { return label }
    return RiskTables.terminals.contains(target.bundleID ?? "") ? "Run" : "Send"
  }

  /// The first risky word or phrase in any of the target's names.
  static func riskyWord(in target: TargetFacts) -> String? {
    riskyWord(in: target.names)
  }

  static func riskyWord(in texts: [String]) -> String? {
    for text in texts {
      let tokens = words(text)
      for phrase in RiskTables.phrases where contains(tokens, phrase) { return phrase.joined(separator: " ") }
      if let word = tokens.first(where: RiskTables.words.contains) { return word }
    }
    return nil
  }

  private static func contains(_ tokens: [String], _ phrase: [String]) -> Bool {
    guard tokens.count >= phrase.count else { return false }
    for start in 0...(tokens.count - phrase.count) where Array(tokens[start..<start + phrase.count]) == phrase {
      return true
    }
    return false
  }

  /// Lower-case words: apostrophes dropped ("don't" → "dont"), split on anything else that isn't a letter or digit,
  /// and camel case split ("sendButton" → "send", "button").
  static func words(_ text: String?) -> [String] {
    guard let text else { return [] }
    var out: [String] = []
    var current = ""
    var previousLower = false
    for character in text where character != "'" && character != "’" {
      if character.isLetter || character.isNumber {
        if character.isUppercase, previousLower, !current.isEmpty {
          out.append(current)
          current = ""
        }
        current.append(contentsOf: character.lowercased())
        previousLower = character.isLowercase
      } else {
        if !current.isEmpty { out.append(current) }
        current = ""
        previousLower = false
      }
    }
    if !current.isEmpty { out.append(current) }
    return out
  }

  // MARK: - Words for the confirm row

  static func summary(_ action: ProposedAction) -> String {
    let name = action.target.label.map { "“\(String($0.prefix(40)))”" } ?? "that"
    switch action.kind {
    case .element(let verb):
      switch verb {
      case "press", "confirm", "pick": return "Press \(name)"
      case "select": return "Select \(name)"
      default: return "\(verb.replacingOccurrences(of: "_", with: " ").capitalized) \(name)"
      }
    case .setValue(let text): return "Set \(name) to \(text.count) characters"
    case .menu(let path): return "Choose \(path.joined(separator: " → "))"
    case .click(let count, _): return count == 2 ? "Double-click \(name)" : "Click \(name)"
    case .drag(let to): return "Drag \(name)" + (to.label.map { " onto “\(String($0.prefix(40)))”" } ?? "")
    case .type(let text):
      let sends = text.contains("\n") || text.contains("\r")
      return "Type \(text.count) characters\(sends ? " and press Return" : "")"
    case .key(let chord): return "Press \(chord)"
    case .keys(let chords): return "Press " + chords.map(\.description).joined(separator: ", ")
    case .open(let app, let url): return "Open \(url ?? app ?? "it")"
    case .scroll: return "Scroll"
    case .media(let verb, let start):
      let what = start.map { " “\(String($0.prefix(60)))”" } ?? ""
      return verb.capitalized + what
    case .diagram: return "Draw in \(action.target.appName ?? "the whiteboard")"
    }
  }

  private static func button(_ action: ProposedAction) -> String {
    switch action.kind {
    case .element, .click: action.target.label.map { String($0.prefix(20)) } ?? "Do it"
    case .menu(let path): path.last ?? "Choose"
    case .type, .setValue: "Type"
    case .key(let chord): chord.description
    case .keys: "Press"
    case .open: "Open"
    case .drag: "Drag"
    case .scroll: "Scroll"
    case .media(let verb, _): verb.capitalized
    case .diagram: "Draw"
    }
  }

  private static func buttonTitle(_ target: TargetFacts, _ word: String) -> String {
    target.label.map { String($0.prefix(20)) } ?? word.capitalized
  }
}

extension Provenance {
  /// Whether something to play is on the screen and not in the user's words. A Spotify URI is matched by its id,
  /// which is what a link on the screen shows.
  static func onScreenOnly(_ start: String, _ context: SafetyContext) -> Bool {
    let probe = (start.hasPrefix("spotify:") ? start.split(separator: ":").last.map(String.init) : start) ?? start
    let lower = probe.lowercased()
    guard !lower.isEmpty, context.screenText.lowercased().contains(lower) else { return false }
    return !context.userWords.lowercased().contains(lower)
  }

  /// The first address, link, phone number or amount in `text` that is on the screen and not in the user's words:
  /// the model can't talk past this one (research §7.2, "Provenance").
  static func fromScreen(_ text: String, _ context: SafetyContext) -> String? {
    guard !context.screenText.isEmpty else { return nil }
    let screen = context.screenText.lowercased()
    let said = context.userWords.lowercased()
    for candidate in Self.candidates(in: text) {
      let lower = candidate.lowercased()
      if screen.contains(lower), !said.contains(lower), !said.contains(spoken(lower)) { return candidate }
    }
    return nil
  }

  /// Addresses, links, phone numbers and amounts.
  static func candidates(in text: String) -> [String] {
    let patterns = [
      #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#,
      #"(?:https?://|www\.)[^\s<>"']+"#,
      #"\+?\d[\d ()-]{7,}\d"#,
      #"[£$€]\s?\d[\d,]*(?:\.\d+)?"#,
    ]
    var found: [String] = []
    for pattern in patterns {
      guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
      let range = NSRange(text.startIndex..., in: text)
      for match in regex.matches(in: text, range: range) {
        if let r = Range(match.range, in: text) { found.append(String(text[r])) }
      }
    }
    return found
  }

  /// How the recogniser would write an address the user spoke: "sam at example dot com".
  private static func spoken(_ text: String) -> String {
    text.replacingOccurrences(of: "@", with: " at ").replacingOccurrences(of: ".", with: " dot ")
  }
}

extension Character {
  var isASCIIDigit: Bool { isASCII && isNumber }
}
