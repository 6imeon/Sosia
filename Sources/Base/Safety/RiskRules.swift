import Foundation

/// The deterministic half of the confirm gate (SPEC §11; docs/research/eyes-hands-safety.md §7.2). Pure: the same
/// action and context always give the same verdict. The model's own `ask_confirm` is the other half; either one
/// stops the action.
public enum RiskRules {
  /// The rules' answer. What the owner said never to touch without asking (plan 68) then asks, whatever the settings
  /// let through; a block stays one.
  public static func evaluate(_ action: ProposedAction, _ context: SafetyContext) -> RiskVerdict {
    let verdict = judge(action, context)
    guard verdict == .allow, let never = neverTouched(action, context) else { return verdict }
    // Said in the question itself, or the owner can't tell why it is asked.
    return .confirm(
      summary: "\(describe(action))? You said never to touch “\(never)” without asking", button: button(action),
      reason: "you said never without asking: \(never)")
  }

  /// The first of the owner's "never" words that names what a step touches: its control, its window or document,
  /// what is selected, its app, or what it types, plays, opens or picks from a menu. Whole words. Scrolling touches nothing.
  static func neverTouched(_ action: ProposedAction, _ context: SafetyContext) -> String? {
    guard !context.never.isEmpty else { return nil }
    var names = action.target.names + [action.target.appName].compactMap { $0 } + context.around
    switch action.kind {
    case .scroll: return nil
    case .media(_, let start): names += [start].compactMap { $0 }
    case .drag(let to): names += to.names + [to.appName].compactMap { $0 }
    case .menu(let path): names += path
    case .type(let text), .setValue(let text), .diagram(let text): names.append(text)
    case .open(let app, let url): names += [app, url?.removingPercentEncoding ?? url].compactMap { $0 }
    default: break
    }
    // What it touches couldn't all be read: asking is the safe way to be wrong.
    if context.aroundCut { return context.never.first }
    // "WhatsApp" is one word to a person and two in a control's identifier: either way counts.
    let touched = names.flatMap { [words($0), whole($0)] }
    return context.never.first { never in
      [words(never), whole(never)].contains { never in
        !never.isEmpty && touched.contains { $0.count >= never.count && $0.contains(never) }
      }
    }
  }

  /// The same for things that are on no screen, by their names: a lamp, a lock (plan 82).
  public static func neverTouched(named names: [String], _ context: SafetyContext) -> String? {
    neverTouched(ProposedAction(.type(names.joined(separator: "\n")), because: .user), context)
  }

  /// The words as people see them, capitals inside one or not.
  private static func whole(_ text: String) -> [String] {
    text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
  }

  private static func judge(_ action: ProposedAction, _ context: SafetyContext) -> RiskVerdict {
    // A sequence is as strict as its strictest key: any block blocks, else the first key that asks.
    if case .keys(let chords) = action.kind {
      guard !chords.isEmpty else { return .block(reason: "bad_args: no keys to press") }
      if let reason = notAMove(chords, in: action.target) { return .block(reason: reason) }
      let verdicts = chords.map {
        judge(ProposedAction(.key($0), target: action.target, because: action.because), context)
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
    // From here on, each rule names its kinds of step, and the owner's settings may let those kinds through
    // (plan 23). The rules above always ask, and so does every risky step in System Settings (SPEC §11).
    var context = context
    if touched.contains(where: { RiskTables.settingsApps.contains($0.bundleID ?? "") }) {
      context.approvals = .strict
    }
    // Another app's AI asking to do something (plan 30): its own kind, and always asked when it names something
    // that can't be taken back.
    if context.otherAI, let approval = otherAIApproval(action, context) {
      if let hard = approval.hard {
        return .confirm(summary: summary, button: approval.button, reason: "another app's AI asks to \(hard)")
      }
      // The button's own label asks as it would anywhere: money, installs and permissions always (SPEC §11).
      let labels = action.kind.activates ? riskyWords(in: action.target.names) : []
      if let word = labels.first(where: { RiskTables.kind(of: $0) == nil }) {
        return .confirm(summary: summary, button: approval.button, reason: "\(word) can't be undone")
      }
      if context.asks([.otherAI] + labels.map(RiskTables.kind(of:)) + landingKinds(action)) {
        return .confirm(summary: summary, button: approval.button, reason: "another app's AI asks to do something")
      }
      return .allow
    }
    // On a whiteboard's drawing a click or drag only draws, as a diagram step does, and ⌘Z takes it back. The names
    // it inherits from the page around it say nothing about the drawing, so only its own are read for risky words.
    if onWhiteboardCanvas(action) {
      var own = [target.label, target.identifier]
      if case .drag(let to) = action.kind { own += [to.label, to.identifier] }
      let found = riskyWords(in: own.compactMap { $0 })
      if let word = found.first, asks(about: found, context) {
        return .confirm(summary: summary, button: button(action), reason: "\(word) can't be undone")
      }
      return .allow
    }
    if action.kind.activates, let word = riskyWord(in: target), asks(about: riskyWords(in: target.names), context) {
      return .confirm(summary: summary, button: buttonTitle(target, word), reason: "\(word) can't be undone")
    }

    switch action.kind {
    case .element("confirm") where target.isTextEntry:
      // AXConfirm on a field is Return.
      if let risk = returnRisk(target), context.asks(risk.kinds) {
        return .confirm(summary: "Press Return\(place)", button: returnButton(target), reason: risk.reason)
      }
    case .menu(let path):
      if let last = path.last, let word = riskyWord(in: [last]), asks(about: riskyWords(in: [last]), context) {
        return .confirm(summary: summary, button: last, reason: "\(word) can't be undone")
      }
    case .drag(let to):
      let found = riskyWords(in: target.names + to.names)
      if let word = found.first, asks(about: found, context) {
        return .confirm(summary: summary, button: "Drag", reason: "\(word) can't be undone")
      }
    case .key(let chord):
      // Each risky key is judged by one rule. Return is judged by what it does where it lands (a command in a
      // terminal), whatever its modifiers.
      let landing = chord.isReturn ? returnRisk(target) : nil
      if let key = RiskTables.keys[chord] {
        if context.asks(landing?.kinds ?? [key.kind]) {
          return .confirm(
            summary: "Press \(chord)\(place)", button: key.button, reason: "that shortcut can't be undone")
        }
      } else if chord.isReturn, !chord.modifiers.isDisjoint(with: [.cmd, .ctrl, .alt]) {
        if context.asks(landing?.kinds ?? [.messages]) {
          return .confirm(
            summary: "Press \(chord)\(place)", button: "Send", reason: "Return with a modifier often sends or submits")
        }
      } else if ["delete", "forwarddelete"].contains(chord.key), chord.modifiers.contains(.cmd) {
        if context.asks(.deleting) {
          return .confirm(summary: "Press \(chord)\(place)", button: "Delete", reason: "that shortcut deletes")
        }
      } else if let landing, context.asks(landing.kinds) {
        return .confirm(summary: "Press Return\(place)", button: returnButton(target), reason: landing.reason)
      }
    case .type(let text), .setValue(let text):
      if text.contains("\n") || text.contains("\r"), let risk = returnRisk(target), context.asks(risk.kinds) {
        return .confirm(summary: summary, button: returnButton(target), reason: risk.reason)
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

  /// A click, or a drag that starts and ends, on a whiteboard's drawing.
  static func onWhiteboardCanvas(_ action: ProposedAction) -> Bool {
    switch action.kind {
    case .click: action.target.onWhiteboardCanvas
    case .drag(let to): action.target.onWhiteboardCanvas && to.onWhiteboardCanvas
    default: false
    }
  }

  // MARK: - Another app's AI (plan 30)

  /// Words on a button that approve what another app's AI asks.
  static let approvingWords: Set<String> = [
    "allow", "yes", "accept", "approve", "proceed", "continue", "run", "trust", "always", "dont",
  ]
  /// What a prompt can ask that always waits for the owner, whatever they chose: deleting, installing, the network,
  /// money and secrets. The word is put in the reason.
  static let hardWords: [String: String] = [
    "delete": "delete something", "remove": "delete something", "rm": "delete something",
    "install": "install something", "uninstall": "uninstall something", "download": "download something",
    "curl": "use the network", "wget": "use the network", "network": "use the network",
    "internet": "use the network", "fetch": "use the network", "pay": "spend money", "payment": "spend money",
    "purchase": "spend money", "buy": "spend money", "checkout": "spend money", "subscribe": "spend money",
    "subscription": "spend money", "donate": "spend money", "transfer": "spend money",
    "restart": "restart the Mac", "reboot": "restart the Mac", "shutdown": "restart the Mac",
    "password": "use a password", "token": "use a secret", "secret": "use a secret", "credentials": "use a secret",
    "keychain": "use a secret", "sudo": "run as administrator",
  ]
  /// Phrases a prompt can ask that always wait for the owner, as lower-case words.
  static let hardPhrases: [(words: [String], hard: String)] = [
    (["api", "key"], "use a secret"), (["private", "key"], "use a secret"), (["ssh", "key"], "use a secret"),
    (["shut", "down"], "restart the Mac"),
  ]
  /// How much of the newest screen text is read for a prompt's hard words: the prompt is near the end.
  static let promptReach = 1_500

  /// Whether a background task's step approves something another app's AI asks, and if it names something that
  /// always asks (`hard`): a click on an approving button; a lone digit or "y", as terminals' prompts take; or
  /// Return that doesn't send what the task just typed.
  static func otherAIApproval(_ action: ProposedAction, _ context: SafetyContext) -> (button: String, hard: String?)? {
    let button: String
    switch action.kind {
    case .element, .click:
      guard action.kind.activates, action.target.names.flatMap(words).contains(where: approvingWords.contains),
        let label = action.target.label ?? action.target.names.first
      else { return nil }
      button = label
    case .key(let chord):
      guard chord.modifiers.isEmpty else { return nil }
      if chord.isReturn {
        guard !context.typedJustBefore else { return nil }
        button = "Return"
      } else if chord.key == "y" || (chord.key.count == 1 && chord.key.first?.isNumber == true) {
        button = chord.key
      } else {
        return nil
      }
    default:
      return nil
    }
    let near = action.target.names + [String(context.screenText.suffix(promptReach))]
    let tokens = near.flatMap(words)
    let hard =
      tokens.lazy.compactMap { hardWords[$0] }.first
      ?? hardPhrases.first { contains(tokens, $0.words) }?.hard
    return (button, hard)
  }

  /// What a key does where it lands, for another app's AI: Return keeps its own kinds (a command in a terminal, a
  /// message), and an answer key in a terminal is a command too, so those kinds have their say as well.
  private static func landingKinds(_ action: ProposedAction) -> [ApprovalKind?] {
    guard case .key(let chord) = action.kind, let landing = returnRisk(action.target) else { return [] }
    if chord.isReturn { return landing.kinds }
    return landing.kinds.contains(.terminal) ? [.terminal] : []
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
    // It may be another app's, so there may be no step here to hand over (plan 118).
    let keyboardHeld =
      "A password field, in this app or another, has the keyboard, so nothing can be typed. Tell the user that, and what you were about to type."
    switch action.kind {
    case .type(let text), .setValue(let text), .diagram(let text):
      if action.target.isSecure { return "That is a password field. \(handOver)" }
      if context.secureInputOn { return keyboardHeld }
      if looksLikeCard(text) { return "That looks like a card number. \(handOver)" }
      if isCodeField(action.target), looksLikeCode(text) { return "That looks like a security code. \(handOver)" }
    case .key(let chord):
      // In a password field, only moving out of it.
      if action.target.isSecure, !isNavigation(chord) { return "That is a password field. \(handOver)" }
      // Some password field has the keyboard: no key that types or pastes into it.
      if context.secureInputOn, entersText(chord) { return keyboardHeld }
    default:
      break
    }
    return nil
  }

  /// A card number anywhere in the text: 13 to 19 digits in a row, in groups split by spaces, dashes, dots or
  /// slashes, that pass the Luhn check.
  public static func looksLikeCard(_ text: String) -> Bool {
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
      // It asks rather than refuses (plan 40): installing always waits for the owner's Return or click.
      if RiskTables.runnableExtensions.contains(url.pathExtension.lowercased()) {
        return .confirm(summary: summary, button: "Open", reason: "opening it would run or install something")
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

  /// Why Return would do something irreversible here, if it would, and every kind of step it could be: what the
  /// field does, and the default button it would press. A default button whose word has no kind ("Buy") always
  /// asks.
  private static func returnRisk(_ target: TargetFacts) -> (reason: String, kinds: [ApprovalKind?])? {
    let bundle = target.bundleID ?? ""
    var found: (reason: String, kind: ApprovalKind)?
    if RiskTables.terminals.contains(bundle) {
      found = ("Return runs a command", .terminal)
    } else if RiskTables.terminalPanels.contains(bundle), words(target.label).contains("terminal") {
      found = ("Return runs a command", .terminal)
    } else if target.isTextEntry {
      if RiskTables.returnSends.contains(bundle) {
        found = ("Return sends the message", .messages)
      } else if words(target.label).contains("message") {
        found = ("Return may send the message", .messages)
      } else if RiskTables.browsers.contains(bundle), !isSearchOrAddress(target) {
        // A web form's field: Return submits it. Search and address fields only go somewhere.
        found = ("Return may submit the form", .posting)
      }
    }
    let label = target.defaultButtonLabel
    let pressed = label.map { riskyWords(in: [$0]) } ?? []
    var kinds: [ApprovalKind?] = found.map { [$0.kind] } ?? []
    kinds += pressed.map(RiskTables.kind(of:))
    if let found { return (found.reason, kinds) }
    if let label, let word = pressed.first { return ("Return presses \(label) (\(word))", kinds) }
    return nil
  }

  /// Whether the step sends a message, whatever the owner's settings: Return in a message field, a Send button, or text
  /// with a new line in it (plan 80).
  public static func sendsMessage(_ action: ProposedAction) -> Bool {
    let target = action.target
    let landing = returnRisk(target)
    let landsOnMessage = landing?.kinds.contains(.messages) == true
    switch action.kind {
    case .key(let chord):
      if chord.isReturn {
        // With a modifier, Return often sends where nothing says what it does.
        return landsOnMessage || (landing == nil && !chord.modifiers.isDisjoint(with: [.cmd, .ctrl, .alt]))
      }
      return RiskTables.keys[chord]?.kind == .messages
    case .type(let text), .setValue(let text):
      return landsOnMessage && text.contains(where: \.isNewline)
    case .menu(let path):
      return path.last.map { sends([$0]) } ?? false
    case .element("confirm") where target.isTextEntry:
      return landsOnMessage
    case .element, .click:
      return action.kind.activates && sends(target.names)
    default:
      return false
    }
  }

  /// Whether text would send itself as it is typed: where Return sends, a new line does, and there would be no last look
  /// at the chat (plan 80). A new line in the middle is only a paragraph in a mail.
  public static func sendsAsTyped(_ action: ProposedAction) -> Bool {
    guard case .type(let text) = action.kind, sendsMessage(action) else { return false }
    return text.last?.isNewline == true || RiskTables.returnSends.contains(action.target.bundleID ?? "")
  }

  /// Whether the step only sends what is in the message field, so the question can say that in place of the step: Return
  /// there, or a button that says no more than Send. "Send £50" says more.
  public static func isPlainSend(_ action: ProposedAction) -> Bool {
    switch action.kind {
    case .key(let chord):
      chord.isReturn && returnRisk(action.target)?.kinds.contains(.messages) == true
    case .element("confirm") where action.target.isTextEntry: true
    case .element, .click:
      ["send", "send message", "send now"].contains(words(action.target.label).joined(separator: " "))
    default: false
    }
  }

  /// Whether the step writes in a message field, so the chat above it is what it answers (plan 80).
  public static func writesMessage(_ action: ProposedAction) -> Bool {
    switch action.kind {
    case .type, .setValue:
      returnRisk(action.target)?.kinds.contains(.messages) == true && !isSearchOrAddress(action.target)
    default: false
    }
  }

  private static func sends(_ names: [String]) -> Bool {
    riskyWords(in: names).contains { RiskTables.kind(of: $0) == .messages }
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
    riskyWords(in: texts).first
  }

  /// Every risky word and phrase in the texts, phrases first in each: "Confirm & Pay" is both agreeing and money.
  static func riskyWords(in texts: [String]) -> [String] {
    var found: [String] = []
    for text in texts {
      let tokens = words(text)
      for phrase in RiskTables.phrases where contains(tokens, phrase) { found.append(phrase.joined(separator: " ")) }
      found += tokens.filter(RiskTables.words.contains)
    }
    return found
  }

  /// Whether the rules let a step through only because of the owner's settings: with every kind asking, it would
  /// have asked. The log marks such steps, and `ask_confirm` skips its row only for them.
  public static func allowedOnlyBySettings(
    _ action: ProposedAction, _ verdict: RiskVerdict, _ context: SafetyContext
  ) -> Bool {
    guard verdict == .allow, context.approvals != .strict else { return false }
    var strict = context
    strict.approvals = .strict
    return evaluate(action, strict) != .allow
  }

  /// Whether a step whose labels hold these risky words asks: it does if any word always asks, or any word's kind
  /// isn't let through.
  private static func asks(about found: [String], _ context: SafetyContext) -> Bool {
    context.asks(found.map(RiskTables.kind(of:)))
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

  public static func summary(_ action: ProposedAction) -> String {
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

  /// How many words in a row of `text` are on the screen in the same order, and not in the user's words: the longest
  /// such run, `longestRun` at most. Only counted (plan 65), to learn how often a step types what it read. Capitals
  /// and punctuation don't matter. Long or repetitive text is looked at in part, so a step never waits for it.
  public static func copiedRun(_ text: String, _ context: SafetyContext) -> Int {
    let typed = Array(words(text).prefix(400))
    let (screen, said) = (places(words(context.screenText)), places(words(context.userWords)))
    var longest = 0
    for start in typed.indices where typed.count - start > longest && longest < longestRun {
      let run = run(from: start, of: typed, in: screen)
      // What the owner said as well is theirs, up to where their words stop.
      if run > longest, run > self.run(from: start, of: typed, in: said) { longest = run }
    }
    return longest
  }

  private static let longestRun = 40

  private static func words(_ text: String) -> [Substring] {
    text.lowercased().split { !$0.isLetter && !$0.isNumber }
  }

  private static func places(_ words: [Substring]) -> (words: [Substring], places: [Substring: [Int]]) {
    (words, Dictionary(grouping: words.indices, by: { words[$0] }))
  }

  /// How far `typed` from `start` runs on, word for word, in `other`: at any of the last places its first word is.
  private static func run(
    from start: Int, of typed: [Substring], in other: (words: [Substring], places: [Substring: [Int]])
  ) -> Int {
    (other.places[typed[start]] ?? []).suffix(200).reduce(0) { longest, place in
      var length = 1
      while length < longestRun, start + length < typed.count, place + length < other.words.count,
        typed[start + length] == other.words[place + length]
      { length += 1 }
      return max(longest, length)
    }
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
