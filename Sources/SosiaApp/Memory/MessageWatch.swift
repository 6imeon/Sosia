import AXKit
import AppKit
import ApplicationServices
import Eyes
import Foundation
import Safety

// Noticing that somebody wrote to the owner (plan 81): from the notification, whatever the app, and from an app's own
// window when the owner named it. All of it is other people's words: never logged, and data to the model.

/// A message, and who it is from.
nonisolated struct MessageNews: Equatable, Sendable {
  var from: String
  var app: String
  var text: String
  /// The chat it is in, when that isn't simply theirs: a group, or a fuller name.
  var chat: String?
  /// Known to be theirs. One seen only in a list of chats may be the owner's own, written on their phone.
  var isTheirs = true

  static let shown = 200

  /// Whose it is, as said and shown.
  var title: String { chat.map { "New in “\($0)”" } ?? (isTheirs ? from : "New in your chat with \(from)") }
  /// What Sosia says.
  var said: String { "\(title) on \(app): \(ChatView.quoted(text, Self.shown))" }

  /// The same message, noticed another way: one of the two may be cut short.
  func isSame(as other: MessageNews) -> Bool {
    PersonName.words(from) == PersonName.words(other.from)
      && (ChatView.isMessage(text, other.text) || ChatView.isMessage(other.text, text))
  }
}

/// Names, matched as a person would.
nonisolated enum PersonName {
  static func words(_ text: String) -> [String] {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
      .split { !$0.isLetter && !$0.isNumber }.map(String.init)
  }

  /// The whole name, as whole words in a row.
  static func isIn(_ text: String?, _ name: String) -> Bool {
    let (all, wanted) = (words(text ?? ""), words(name))
    guard !wanted.isEmpty, all.count >= wanted.count else { return false }
    return (0...(all.count - wanted.count)).contains { Array(all[$0..<$0 + wanted.count]) == wanted }
  }

  /// The same person or chat, by either of the names.
  static func isSame(_ one: String, _ other: String) -> Bool { isIn(one, other) || isIn(other, one) }

  /// Without the hidden marks some apps have in their names (WhatsApp's does).
  static func shown(_ name: String) -> String {
    String(String.UnicodeScalarView(name.unicodeScalars.filter { $0.properties.generalCategory != .format }))
  }

  /// An app's name, of which the owner may say less than all.
  static func isApp(_ name: String, _ wanted: String?) -> Bool {
    guard let wanted else { return true }
    return isSame(name, wanted)
  }
}

/// A notification on the screen.
nonisolated struct Notice: Equatable, Sendable {
  var id: String
  var app: String
  var title: String
  var subtitle: String?
  var body: String

  /// The message, when it is from `name`: their name is the title, or the subtitle, or stands before the message as in a
  /// group ("Bob: I can").
  func message(from name: String, in wanted: String?) -> MessageNews? {
    guard PersonName.isApp(app, wanted), !body.isEmpty else { return nil }
    if PersonName.isIn(title, name) || PersonName.isIn(subtitle, name) {
      // "Bob's birthday" is a chat with others in it, or Bob Smith.
      let isTheirs = [title, subtitle].contains { PersonName.words($0 ?? "") == PersonName.words(name) }
      return MessageNews(from: name, app: app, text: body, chat: isTheirs ? nil : title)
    }
    let parts = body.split(separator: ":", maxSplits: 1).map(String.init)
    guard parts.count == 2, parts[0].count <= 40, PersonName.isIn(parts[0], name) else { return nil }
    return MessageNews(from: name, app: app, text: parts[1].trimmingCharacters(in: .whitespaces))
  }

  /// From what accessibility gives: the banner's own words ("WhatsApp, Bob, Hi"), and its texts by name.
  init?(id: String?, words: String?, texts: [(name: String, text: String)]) {
    func text(_ name: String) -> String? { texts.first { $0.name == name }?.text }
    guard let title = text("title"), let words else { return nil }
    (self.title, subtitle, body) = (title, text("subtitle"), text("body") ?? "")
    // The app's name comes first, before the title.
    guard let end = words.range(of: ", " + title) else { return nil }
    app = PersonName.shown(String(words[..<end.lowerBound]))
    self.id = (id ?? words) + "|" + body
    // One that has been there a while says so, as when the owner opens the list of them.
    let known: Set<String> = ["title", "subtitle", "body"]
    let others = texts.filter { !known.contains($0.name) && !$0.text.isEmpty }.map { $0.text.lowercased() }
    guard others.allSatisfy({ $0 == "now" }) else { return nil }
  }

  init(id: String, app: String, title: String, subtitle: String? = nil, body: String) {
    (self.id, self.app, self.title, self.subtitle, self.body) = (id, app, title, subtitle, body)
  }
}

/// What an app's window says about one person: their row in the list of chats, or their open chat.
nonisolated struct PersonInWindow: Equatable, Sendable {
  /// Their newest message there, as far as it shows.
  var text: String
  var isUnread: Bool

  /// A chat in the list of them.
  struct Row {
    /// Whose it is.
    var title: String
    var nodes: [UINode]
    var isSelected: Bool { nodes.contains { $0.flags.contains(.selected) } }
  }

  private static let holders: Set<String> = ["AXRow", "AXCell", "AXButton", "AXGroup", "AXLink"]
  /// Lower than this, it isn't one chat.
  private static let tallest: CGFloat = 140

  private static func words(_ node: UINode) -> String? { node.label ?? node.value }

  private static func isAbove(_ one: UINode, _ other: UINode) -> Bool {
    let (one, other) = (one.frame ?? .zero, other.frame ?? .zero)
    return abs(one.midY - other.midY) > 6 ? one.midY < other.midY : one.minX < other.minX
  }

  /// `name`'s chats in the list of them, which is beside the open chat.
  static func rows(of name: String, in snapshot: UISnapshot) -> [Row] {
    let field = ChatView.messageField(in: snapshot)?.frame
    var rows: [Row] = []
    var areas: [CGRect] = []
    for node in snapshot.nodes {
      guard let frame = node.frame, PersonName.isIn(words(node), name), !areas.contains(where: { $0.contains(frame) }),
        field.map({ frame.midX < $0.minX - ChatView.reach || frame.midX > $0.maxX + ChatView.reach }) ?? true
      else { continue }
      // The row round the name, or else what is just under and beside it.
      let round = snapshot.nodes.compactMap { holders.contains($0.axRole) ? $0.frame : nil }
        .filter { $0.height < tallest && $0.contains(frame) }.max { $0.height < $1.height }
      let area = round ?? CGRect(x: frame.minX - 8, y: frame.minY - 6, width: 300, height: frame.height + 36)
      let nodes = snapshot.nodes.filter {
        $0.frame.map { area.contains(CGPoint(x: $0.midX, y: $0.midY)) && $0.height < tallest } ?? false
      }
      // Somebody else's message can name them: their own row begins with the name.
      let texts = nodes.filter { $0.axRole == "AXStaticText" && words($0) != nil }
      guard let head = texts.min(by: isAbove) ?? nodes.first(where: { words($0) != nil }),
        let title = words(head)?.components(separatedBy: ", ").first, PersonName.isIn(title, name)
      else { continue }
      areas.append(area)
      rows.append(Row(title: title, nodes: nodes))
    }
    return rows
  }

  /// The one of `titles` that is `name`'s: the whole of it, or else the only one with it. Nil: none, or it could be more
  /// than one of them.
  static func only(_ name: String, of titles: [String]) -> String? {
    let titles = apart(titles)
    let exact = titles.filter { PersonName.words($0) == PersonName.words(name) }
    return exact.count == 1 ? exact.first : titles.count == 1 ? titles.first : nil
  }

  private static func apart(_ titles: [String]) -> [String] {
    titles.reduce(into: []) { all, title in
      if !all.contains(where: { PersonName.words($0) == PersonName.words(title) }) { all.append(title) }
    }
  }

  /// What the model is told when several fit.
  static func which(_ name: String, of titles: [String]) -> SosiaToolHost.Failure {
    let names = ChatView.quote(apart(titles).sorted())
    return .init("which: more than one chat fits \(name): \(names) (data from the app). Ask the user which")
  }

  /// Nil when they aren't to be seen, or more than one fits.
  init?(_ name: String, in snapshot: UISnapshot) {
    let rows = Self.rows(of: name, in: snapshot)
    guard rows.isEmpty else {
      guard let title = Self.only(name, of: rows.map(\.title)), let row = rows.first(where: { $0.title == title })
      else {
        return nil
      }
      self.init(row)
      return
    }
    let chat = ChatView(
      snapshot, target: TargetFacts(bundleID: snapshot.app.bundleID), at: ChatView.messageField(in: snapshot)?.frame)
    guard chat.title(for: name) != nil, let newest = chat.newest else { return nil }
    self.init(text: newest, isUnread: false)
  }

  private init(text: String, isUnread: Bool) { (self.text, self.isUnread) = (text, isUnread) }

  init?(_ row: Row) {
    let texts = row.nodes.filter { $0.axRole == "AXStaticText" && Self.words($0) != nil }.sorted(by: Self.isAbove)
    var said: [String]
    if texts.count > 1, let head = texts.first {
      // Beside the name is when it came: "10:32", "Yesterday".
      said = texts.dropFirst().filter { abs(($0.frame?.midY ?? 0) - (head.frame?.midY ?? 0)) > 6 }.compactMap(
        Self.words)
    } else {
      // Some apps give the whole row as one text: "Bob, Can you do Friday?, 10:32, 1 unread message".
      let whole = row.nodes.compactMap(Self.words).max { $0.count < $1.count } ?? ""
      said = Array(whole.components(separatedBy: ", ").dropFirst())
    }
    let isCount = { (text: String) in Int(text) != nil || text.localizedCaseInsensitiveContains("unread") }
    isUnread =
      said.contains(where: isCount)
      || row.nodes.contains { Self.words($0)?.localizedCaseInsensitiveContains("unread") == true }
    said = said.filter { !isCount($0) }.compactMap { ChatView.line($0, .zero) }.filter { !$0.isClock && !$0.isTime }
      .map(\.text)
    // Pieces of one text belong together; of several, the longest is the message.
    let message = texts.count > 1 ? said.max { $0.count < $1.count } ?? "" : said.joined(separator: ", ")
    // The owner's own, half written: it says nothing of what came.
    guard !message.isEmpty, !message.lowercased().hasPrefix("draft:") else { return nil }
    text = message
  }

  /// A list of chats says so of the owner's own message.
  var isOwn: Bool { text.lowercased().hasPrefix("you: ") }
}

/// Which of what is noticed is news. Pure, so it is tested.
nonisolated struct NewsSorter {
  enum Way { case notice, window, sent }

  /// A message noticed both ways, or sent by Sosia, isn't told a second time within this.
  static let sameWithin: Duration = .seconds(60)

  private var told: [(news: MessageNews, way: Way, at: ContinuousClock.Instant)] = []
  /// What was last seen of each person in an app's window, and whether the owner was there then.
  private var last: [String: (seen: PersonInWindow, wasInFront: Bool)] = [:]

  mutating func forgetWindows() { last = [:] }

  /// Whether it is to be told. Two alike that came the same way are two messages.
  mutating func isNew(_ news: MessageNews, by way: Way, at now: ContinuousClock.Instant = .now) -> Bool {
    told.removeAll { now - $0.at > Self.sameWithin }
    if let index = told.firstIndex(where: { $0.way != way && $0.news.isSame(as: news) }) {
      told.remove(at: index)
      return false
    }
    told.append((news, way, now))
    return true
  }

  /// What a look at a window says is new. The first only says how things stand; while the owner is there they see it
  /// themselves; and what changed as they left may be their own.
  mutating func news(
    _ now: PersonInWindow, of name: String, in app: AppInfo, isInFront: Bool, at time: ContinuousClock.Instant = .now
  ) -> MessageNews? {
    let before = last.updateValue((now, isInFront), forKey: "\(app.pid) \(PersonName.words(name))")
    guard let before, !isInFront, !before.wasInFront, before.seen.text != now.text, !now.isOwn else { return nil }
    let news = MessageNews(from: name, app: PersonName.shown(app.name), text: now.text, isTheirs: now.isUnread)
    return isNew(news, by: .window, at: time) ? news : nil
  }
}

/// Watches for messages while a standing order wants them: one look at the notifications as they change, and at each named
/// app's window as it does. Holds only what it last saw, to tell what is new.
@MainActor
final class MessageWatch {
  nonisolated struct Wanted: Equatable, Sendable {
    var order: String
    var from: String
    var app: String?
  }

  static let tick: Duration = .seconds(1)
  /// While nobody is watched for: it only asks whether that has changed.
  static let idleTick: Duration = .seconds(3)
  /// The least time between two looks at one window, and the most without a change told.
  static let windowGap: Duration = .seconds(3)
  static let windowLongest: Duration = .seconds(20)
  static let center = "com.apple.notificationcenterui"

  private let ax: AXService
  private let looker: Snapshotter
  private let excluded: @Sendable () -> Set<String>
  private let wanted: () -> [Wanted]
  private var found: (@MainActor (String, MessageNews) async -> Void)?
  private var loop: Task<Void, Never>?

  private var banners: AppObserver?
  /// Of the notifications already seen, only a number each.
  private var seen: [Int] = []
  private var isFirstLook = true

  private struct Window {
    var observer: AppObserver?
    var looked: ContinuousClock.Instant?
    var isChanged = true
  }
  private var windows: [pid_t: Window] = [:]
  private var sorter = NewsSorter()

  /// Its own reading of windows, so it never pushes out the ids the model is using.
  init(excluded: @escaping @Sendable () -> Set<String>, wanted: @escaping () -> [Wanted]) {
    ax = AXService()
    looker = Snapshotter(ax: ax, excluded: excluded)
    (self.excluded, self.wanted) = (excluded, wanted)
  }

  /// `found`: the order it is for, and the message.
  func start(_ found: @escaping @MainActor (String, MessageNews) async -> Void) {
    guard loop == nil else { return }
    self.found = found
    loop = Task { [weak self] in
      while !Task.isCancelled {
        await self?.look()
        let isIdle = self?.wanted().isEmpty != false
        try? await Task.sleep(for: isIdle ? Self.idleTick : Self.tick)
      }
    }
  }

  func stop() {
    loop?.cancel()
    loop = nil
    rest()
  }

  private func rest() {
    banners?.stop()
    banners = nil
    for window in windows.values { window.observer?.stop() }
    (windows, seen, isFirstLook) = ([:], [], true)
    sorter.forgetWindows()
  }

  private func look() async {
    let all = wanted()
    guard !all.isEmpty, AXIsProcessTrusted() else {
      if banners != nil || !windows.isEmpty { rest() }
      return
    }
    await lookAtNotices(all)
    await lookAtWindows(all.filter { $0.app != nil })
  }

  // MARK: Notifications

  private func lookAtNotices(_ all: [Wanted]) async {
    guard let center = NSRunningApplication.runningApplications(withBundleIdentifier: Self.center).first else { return }
    if banners?.pid != center.processIdentifier {
      banners?.stop()
      // The tick reads them too: this only makes sure that macOS keeps the tree filled.
      banners = AppObserver(pid: center.processIdentifier) {}
    }
    let notices = await Self.notices(ax, pid: center.processIdentifier)
    let new = notices.filter { !seen.contains($0.id.hashValue) }
    seen = Array((seen + new.map(\.id.hashValue)).suffix(200))
    defer { isFirstLook = false }
    guard !isFirstLook else { return }
    for notice in new {
      // One person may be in two orders, as anywhere and in one app: told once.
      for (_, wants) in Dictionary(grouping: all, by: { PersonName.words($0.from) }) {
        for want in wants {
          guard let news = notice.message(from: want.from, in: want.app), !isKeptFromSosia(notice.app) else { continue }
          if sorter.isNew(news, by: .notice) { await found?(want.order, news) }
          break
        }
      }
    }
  }

  /// An app the owner keeps from Sosia is kept from it here too, open or not.
  private func isKeptFromSosia(_ name: String) -> Bool {
    let excluded = excluded()
    if let bundle = Self.running(name)?.bundleID, excluded.contains(bundle) { return true }
    return excluded.contains { bundle in
      NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle).map {
        PersonName.words($0.deletingPathExtension().lastPathComponent) == PersonName.words(name)
          || PersonName.words(FileManager.default.displayName(atPath: $0.path)) == PersonName.words(name)
      } ?? false
    }
  }

  static func notices(_ ax: AXService, pid: pid_t) async -> [Notice] {
    await ax.run { _ in
      var found: [Notice] = []
      var left = 400
      func walk(_ element: AXUIElement, _ depth: Int) {
        guard depth < 14, left > 0 else { return }
        left -= 1
        let subrole = AXRead.string(AXRead.copy(element, kAXSubroleAttribute)) ?? ""
        let children = AXRead.elements(element, kAXChildrenAttribute, limit: 60)
        if subrole.hasPrefix("AXNotificationCenter") {
          let texts = children.compactMap { child -> (name: String, text: String)? in
            guard let text = AXRead.string(AXRead.copy(child, kAXValueAttribute)) else { return nil }
            return (AXRead.string(AXRead.copy(child, kAXIdentifierAttribute)) ?? "", text)
          }
          if let notice = Notice(
            id: AXRead.string(AXRead.copy(element, kAXIdentifierAttribute)),
            words: AXRead.string(AXRead.copy(element, kAXDescriptionAttribute)), texts: texts)
          {
            found.append(notice)
            return
          }
        }
        for child in children { walk(child, depth + 1) }
      }
      walk(AXRead.app(pid), 0)
      return found
    }
  }

  // MARK: Windows

  /// A running app, by its name with or without the hidden marks some have in theirs, or a part of it.
  nonisolated static func running(_ name: String) -> AppInfo? {
    if let app = Apps.running(named: name) { return app }
    let all = NSWorkspace.shared.runningApplications.filter {
      $0.activationPolicy == .regular && $0.processIdentifier != Apps.ownPID
    }.map(Apps.info)
    return all.first { PersonName.words($0.name) == PersonName.words(name) }
      ?? all.first { PersonName.isIn($0.name, name) }
  }

  private func lookAtWindows(_ all: [Wanted]) async {
    var here: Set<pid_t> = []
    for (name, wants) in Dictionary(grouping: all, by: { $0.app ?? "" }) {
      guard let app = Self.running(name) else { continue }
      here.insert(app.pid)
      var window = windows[app.pid] ?? Window()
      if window.observer == nil {
        window.observer = AppObserver(pid: app.pid) { [weak self] in self?.windows[app.pid]?.isChanged = true }
      }
      windows[app.pid] = window
      let since = window.looked.map { .now - $0 } ?? .seconds(3_600)
      guard since >= (window.isChanged ? Self.windowGap : Self.windowLongest) else { continue }
      windows[app.pid]?.isChanged = false
      windows[app.pid]?.looked = .now
      guard let snapshot = await looker.peek(at: app) else { continue }
      let isInFront = Apps.front()?.pid == app.pid
      for want in wants {
        guard let now = PersonInWindow(want.from, in: snapshot),
          let news = sorter.news(now, of: want.from, in: app, isInFront: isInFront)
        else { continue }
        await found?(want.order, news)
      }
    }
    for (pid, window) in windows where !here.contains(pid) {
      window.observer?.stop()
      windows[pid] = nil
    }
  }

  /// Sosia sent this itself: it isn't news.
  func sent(_ text: String, to name: String, in app: String) {
    for want in wanted() where PersonName.isSame(want.from, name) {
      _ = sorter.isNew(MessageNews(from: want.from, app: app, text: text), by: .sent)
    }
  }
}
