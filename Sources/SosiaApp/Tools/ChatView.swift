import AXKit
import CoreGraphics
import Eyes
import Foundation
import Safety

/// A chat as it is on the screen: the texts above the message field, and the message in it. Read before a message is
/// sent, to see whether anything new came since the owner was asked (plan 80). Holds screen text: never log it.
nonisolated struct ChatView: Sendable, Equatable {
  struct Line: Sendable, Equatable {
    /// The text without its receipt, on one line.
    var text: String
    var frame: CGRect
    /// A button and the like: it counts when it is new, but isn't quoted as the newest message.
    var isControl = false
    /// Ticks on by itself: "2 min ago", "online".
    var isClock = false

    fileprivate var key: String { text.lowercased() }
    /// Only a time on the clock, such as "10:32": mostly a message's own, but it can be the message.
    var isTime: Bool { ChatView.matches(text, ChatView.time) }
  }

  /// In the app's own order. By their places, messages scrolled away under the chat's name would change places with it.
  var lines: [Line]
  /// The message about to go; nil when it wasn't found or isn't written yet.
  var draft: String?
  /// It is a chat, not a form that happens to have a Send button: the question then quotes the newest message.
  var isChat: Bool
  /// Some of the window wasn't read in time.
  var isPartial = false
  /// Nothing is read for a long way above the message field: a very short chat, or messages the app doesn't give.
  var isBlind = false

  // MARK: - Reading

  private static let fields: Set<String> = ["AXTextArea", "AXTextField", "AXComboBox"]
  private static let controls: Set<String> = [
    "AXButton", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXRadioButton", "AXTab", "AXLink", "AXSlider",
  ]
  /// How far outside the message field a text's middle may be: a short message sits at the edge of the chat, past the
  /// field's own, but the list of other chats is further out.
  static let reach: CGFloat = 90

  /// `at`: the control the step presses or types into.
  init(_ snapshot: UISnapshot, target: TargetFacts, at: CGRect? = nil) {
    let field = Self.field(in: snapshot, at: at)
    let frame = field?.frame ?? at
    draft = field?.value.map(Self.flat).flatMap { $0.isEmpty ? nil : $0 }
    isChat = Self.isChat(target.names + [field?.label].compactMap { $0 }, in: snapshot.app.bundleID)
    isPartial = snapshot.partial || snapshot.cut
    lines = snapshot.nodes.flatMap { node -> [Line] in
      guard node.id != field?.id, !node.isSecure, let place = node.frame else { return [] }
      if let frame {
        // The window's own name, and that of anything else round the field, says nothing about the chat.
        guard !place.contains(frame) else { return [] }
        guard place.midY < frame.minY else { return [] }
        if field != nil, !(frame.minX - Self.reach...frame.maxX + Self.reach).contains(place.midX) { return [] }
      }
      return [node.label, node.value].compactMap { $0 }.compactMap { text in
        Self.line(text, place, isControl: Self.controls.contains(node.axRole))
      }
    }
    if let frame, let top = snapshot.nodes.compactMap(\.frame?.minY).min(), let nearest = newestLine?.frame.maxY {
      isBlind = frame.minY - nearest > (frame.minY - top) * 0.6
    }
  }

  /// A window that couldn't be read at all.
  init(unreadable target: TargetFacts) {
    (lines, isChat) = ([], Self.isChat(target.names, in: target.bundleID))
  }

  private static func isChat(_ names: [String], in bundleID: String?) -> Bool {
    let words = Set(names.joined(separator: " ").lowercased().split { !$0.isLetter }.map(String.init))
    return RiskTables.returnSends.contains(bundleID ?? "") || !words.isDisjoint(with: ["message", "reply", "chat"])
  }

  init(lines: [Line], draft: String? = nil, isChat: Bool = true) {
    (self.lines, self.draft, self.isChat) = (lines, draft, isChat)
  }

  /// The message field: the one the step is in, else the one with the keyboard, else the one with words nearest to it.
  private static func field(in snapshot: UISnapshot, at: CGRect?) -> UINode? {
    let all = snapshot.nodes.filter {
      fields.contains($0.axRole) && $0.axSubrole != "AXSearchField" && !$0.isSecure && $0.frame != nil
    }
    if let at, let same = all.first(where: { $0.frame == at }) { return same }
    if let focused = all.first(where: { $0.flags.contains(.focused) }) { return focused }
    let written = all.filter { $0.value?.isEmpty == false }
    guard let at else { return written.last }
    func far(_ node: UINode) -> CGFloat {
      guard let frame = node.frame else { return .infinity }
      return hypot(frame.midX - at.midX, frame.midY - at.midY)
    }
    return written.min { far($0) < far($1) }
  }

  private static func flat(_ text: String) -> String {
    text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
  }

  /// A text as a line of the chat, or nil when it says nothing but that somebody is typing or has read it.
  static func line(_ text: String, _ frame: CGRect, isControl: Bool = false) -> Line? {
    let text = flat(text)
    if text.isEmpty || matches(text, typing) || matches(text, receipt) { return nil }
    // Some apps give a whole message as one text: "message, Yep, 10:32, Delivered". Only the receipt at its end goes: a
    // time in a message is part of it.
    var parts = text.components(separatedBy: ", ")
    while parts.count > 1, let last = parts.last, matches(last, receipt) { parts.removeLast() }
    return Line(
      text: parts.joined(separator: ", "), frame: frame, isControl: isControl, isClock: matches(text, ticking))
  }

  private static let time = #"\d{1,2}[:.]\d{2}([:.]\d{2})?\s?([ap]\.?m\.?)?"#
  // In English: elsewhere these ask once more.
  private static let typing = #"(.{1,40} (is|are) )?(typing|recording( audio)?)(…|\.\.\.)?"#
  private static let receipt = #"(delivered|read|seen|sent|played)( (at )?"# + time + "| today| yesterday)?"
  private static let ticking =
    #"just now|now|online|active now|last seen .*"#
    + #"|\d+\s?(s|secs?|seconds?|m|mins?|minutes?|h|hrs?|hours?|d|days?)( ago)?"#

  private static func matches(_ text: String, _ pattern: String) -> Bool {
    text.range(of: "^(\(pattern))$", options: [.regularExpression, .caseInsensitive]) != nil
  }

  /// The chat's own name, when it is with `name`: the first text of the chat in the app's order, or one on its line. By
  /// height alone, messages scrolled away under it would come first; and further on it could be a line of a group's members,
  /// who wrote a message, or a message.
  func title(for name: String) -> String? {
    let texts = lines.filter { !$0.isControl }
    guard let first = texts.first?.frame.midY else { return nil }
    return texts.prefix(4).first {
      abs($0.frame.midY - first) < 9 && $0.text.count <= 60 && PersonName.isIn($0.text, name)
    }?.text
  }

  /// Where a message is written, whether or not it has the keyboard: the field that is called so, or else the lowest.
  static func messageField(in snapshot: UISnapshot) -> UINode? {
    let all = snapshot.nodes.filter {
      fields.contains($0.axRole) && $0.axSubrole != "AXSearchField" && !$0.isSecure && $0.frame != nil
        && $0.label?.localizedCaseInsensitiveContains("search") != true
    }
    return all.last { isChat([$0.label].compactMap { $0 }, in: nil) }
      ?? all.max { ($0.frame?.minY ?? 0) < ($1.frame?.minY ?? 0) }
  }

  /// The chat as it was when `text` was its newest message: what came after that is new. Nil when it isn't there.
  func upTo(_ text: String, from name: String) -> ChatView? {
    guard let line = lines.last(where: { Self.isMessage($0.text, text, from: name) }) else { return nil }
    var before = self
    before.lines = lines.filter { $0.frame.minY <= line.frame.minY }
    before.draft = nil
    return before
  }

  /// Whether a line is the message `text`, whole: "No, Thursday" isn't "No". Some apps put who and when round it, as in
  /// "message, No, 10:32, Received from Bob"; and `text` may be cut short with "…".
  static func isMessage(_ line: String, _ text: String, from name: String = "") -> Bool {
    let (line, wanted) = (flat(line).lowercased(), flat(text).lowercased())
    guard !wanted.isEmpty else { return false }
    for lead in ["", "message, ", "your message, ", name.lowercased() + ", ", name.lowercased() + ": "]
    where line.hasPrefix(lead) {
      let rest = line.dropFirst(lead.count)
      if rest == wanted { return true }
      if wanted.hasSuffix("…"), wanted.count > 15, rest.hasPrefix(wanted.dropLast()) { return true }
      guard rest.hasPrefix(wanted + ", ") else { continue }
      let after = rest.dropFirst(wanted.count + 2).components(separatedBy: ", ")
      if let first = after.first, matches(first, time) { return true }
    }
    return false
  }

  /// Whether `text` stands in the chat now, and didn't in `before`.
  func holds(_ text: String, more before: ChatView) -> Bool {
    func count(_ chat: ChatView) -> Int { chat.lines.count { !$0.isControl && Self.isMessage($0.text, text) } }
    // An older one may have been pushed out of view.
    return count(self) > count(before)
      || newest.map { Self.isMessage($0, text) } == true && before.newest.map { Self.isMessage($0, text) } != true
  }

  // MARK: - What changed

  struct Change: Sendable, Equatable {
    /// New or edited, top to bottom.
    var new: [String] = []
    /// None of what was there is there now: most likely another chat.
    var isElsewhere = false
    /// The newest message is out of view, so one after it would be too.
    var isMoved = false
    /// The message in the field isn't the one the owner was asked about.
    var isRewritten = false
    /// The chat can't be read any more.
    var isLost = false

    var isNothing: Bool { self == Change() }
  }

  /// What the owner hasn't seen in `now`, which was read later than this.
  func change(to now: ChatView) -> Change {
    var change = Change()
    if let draft, draft != now.draft { change.isRewritten = true }
    let (old, new) = (lines.filter { !$0.isClock }, now.lines.filter { !$0.isClock })
    guard new.contains(where: { !$0.isControl }) else {
      change.isLost = old.contains { !$0.isControl }
      return change
    }
    guard !old.isEmpty else {
      change.new = Self.told(new)
      return change
    }
    // Which lines of now are the same as before, in order.
    var from: [Int: Int] = [:]
    let difference = new.map(\.key).difference(from: old.map(\.key))
    var (added, removed) = (Set<Int>(), Set<Int>())
    for step in difference {
      switch step {
      case .insert(let offset, _, _): added.insert(offset)
      case .remove(let offset, _, _): removed.insert(offset)
      }
    }
    for (then, place) in zip(old.indices.filter { !removed.contains($0) }, new.indices.filter { !added.contains($0) }) {
      from[place] = then
    }
    // Buttons are the same in every chat.
    guard from.keys.contains(where: { !new[$0].isControl }) else {
      change.isElsewhere = true
      change.new = Self.told(Array(new.filter { !$0.isControl }.suffix(1)))
      return change
    }
    // Scrolled back: what was there moved down, and what came in just above it is older. An edit or another chat takes
    // something away above it too, and then everything counts.
    var older: Set<Int> = []
    if let first = from.keys.sorted().first(where: { place in
      from[place].map { new[place].frame.minY > old[$0].frame.minY + 4 } ?? false
    }), let then = from[first], !removed.contains(where: { $0 < then }) {
      older = added.filter { $0 < first }
    }
    change.new = Self.told(added.subtracting(older).sorted().map { new[$0] })
    if let newest = newestLine, change.new.isEmpty, !from.values.contains(where: { old[$0] == newest }) {
      change.isMoved = true
    }
    // "Now" or "online" can be a message. It is then under what was the newest one; one that only ticked on took the
    // place of another.
    if change.new.isEmpty, !change.isMoved {
      let (clocks, ticked) = (clocksUnderNewest, now.clocksUnderNewest)
      if ticked.count > clocks.count {
        let known = Set(clocks.map(\.key))
        change.new = Self.told(Array(ticked.filter { !known.contains($0.key) }.suffix(1)))
      }
    }
    return change
  }

  /// Texts to show, top to bottom, without one that another of them holds.
  private static func told(_ all: [Line]) -> [String] {
    var told: [String] = []
    // A new message brings its own time; a time alone may be the message.
    let said = all.filter { !$0.isTime }
    let lines = said.isEmpty ? all : said
    for text in lines.sorted(by: { $0.frame.minY < $1.frame.minY }).map(\.text)
    where !told.contains(where: { $0.contains(text) }) {
      told.removeAll { text.contains($0) }
      told.append(text)
    }
    return told
  }

  /// The lowest: the app's order may not end with it.
  private var newestLine: Line? {
    lines.filter { !$0.isControl && !$0.isClock && !$0.isTime }.max { $0.frame.minY < $1.frame.minY }
  }
  var newest: String? { newestLine?.text }
  private var clocksUnderNewest: [Line] {
    guard let newestLine else { return [] }
    return lines.filter { $0.isClock && $0.frame.minY > newestLine.frame.minY }
  }

  // MARK: - The question

  /// What the owner is asked: what goes, where, and what it answers. `plain` is the question without a chat, which stays
  /// unless the step only sends what is in the message field (`isPlainSend`).
  func question(
    _ plain: String, app: String?, to: String? = nil, limit: Int = 300, isPlainSend: Bool = true,
    after change: Change? = nil
  )
    -> String
  {
    var words: [String] = []
    if let change, !change.isNothing {
      if change.isLost { words.append("Sosia can't read the chat any more.") }
      if change.isElsewhere { words.append("This isn't the chat it was written for.") }
      if change.isMoved { words.append("The chat has moved, so a new message may be out of view.") }
      if change.isRewritten { words.append("The message has changed.") }
      if !change.new.isEmpty, !change.isElsewhere { words.append("New: " + Self.quote(change.new)) }
    }
    if isPlainSend, isChat, let draft {
      words.append(
        "\(words.isEmpty ? "Send" : "Still send") \(Self.quoted(draft, limit))\(to.map { " to \($0)" } ?? "")\(app.map { " in \($0)" } ?? "")?"
      )
    } else {
      words.append(plain)
    }
    if isChat, change?.new.isEmpty != false || change?.isElsewhere == true {
      // One text at the top, far from the field, is the chat's name.
      if let newest, !isBlind || lines.count(where: { !$0.isControl && !$0.isClock }) > 1 {
        words.append("Newest message: " + Self.quoted(newest, 120))
      } else if change?.isLost != true {
        words.append(Self.unread)
      }
    }
    if isChat, isPartial || isBlind, !words.contains(Self.unread) {
      words.append("Sosia couldn't read all of this chat, so it may miss a new message.")
    }
    return words.joined(separator: "\n")
  }

  private static let unread = "Sosia can't read this chat, so it won't notice a new message."

  /// The last two, and how many more there are.
  static func quote(_ texts: [String]) -> String {
    let shown = texts.suffix(2).map { quoted($0, 120) }.joined(separator: ", ")
    return shown + (texts.count > 2 ? " and \(texts.count - 2) more" : "")
  }

  static func quoted(_ text: String, _ limit: Int) -> String {
    let flat = flat(text)
    return "“" + (flat.count > limit ? "\(flat.prefix(limit))… (\(flat.count) characters)" : flat) + "”"
  }
}
