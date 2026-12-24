import Brain
import Foundation
import Hands
import Synchronization
import os

/// Something the owner asked to be told, at a time or when a file appears (plan 75). It only tells.
nonisolated struct StandingOrder: Codable, Equatable, Sendable, Identifiable {
  enum Repeats: String, Codable, CaseIterable, Sendable { case daily, weekdays, weekly }

  var id = UUID().uuidString
  /// What Sosia says then.
  var say: String
  /// When, for one that goes by the clock: the next time.
  var at: Date?
  var repeats: Repeats?
  /// Where a file is to appear.
  var folder: String?
  /// Words in its name; nil for any file.
  var file: String?
  /// For each file, not only the first.
  var isEach = false
  /// For each file: those told already, and when each had changed.
  var told: [String: Date]?
  /// The time zone `at` was worked out in: nine o'clock is nine where the owner is.
  var zone: String?
  /// Files from before this don't count.
  var since = Date.now
  var isPaused = false

  static let sayLimit = 200

  /// "every weekday at 09:00", "when a new file with “export” in its name is in ~/Movies".
  var when: String {
    if let at {
      let time = at.formatted(
        Date.FormatStyle(locale: Locale(identifier: "en_GB")).hour(.twoDigits(amPM: .omitted)).minute())
      switch repeats {
      case .daily: return "every day at \(time)"
      case .weekdays: return "every weekday at \(time)"
      case .weekly:
        let day = at.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB")).weekday(.wide))
        return "every \(day) at \(time)"
      case nil: return "on \(SosiaToolHost.said((at, false)))"
      }
    }
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let place = (folder ?? "").replacing(home, with: "~", maxReplacements: 1)
    return "\(isEach ? "each time" : "when") a new file\(file.map { " with “\($0)” in its name" } ?? "") is in \(place)"
  }

  /// The next time after `now`, for one that repeats.
  func next(after now: Date, calendar: Calendar = .current) -> Date? {
    guard let at, let repeats else { return nil }
    var made = calendar
    if let zone, let zone = TimeZone(identifier: zone) { made.timeZone = zone }
    // By the clock on the wall, so a clock change or another time zone doesn't move it.
    var wall = made.dateComponents([.hour, .minute], from: at)
    if repeats == .weekly { wall.weekday = made.component(.weekday, from: at) }
    var time = now
    repeat {
      guard let later = calendar.nextDate(after: time, matching: wall, matchingPolicy: .nextTime) else { return nil }
      time = later
    } while repeats == .weekdays && calendar.isDateInWeekend(time)
    return time
  }

  /// Its next time, where the owner is now.
  mutating func move(after now: Date, calendar: Calendar = .current) {
    guard let next = next(after: now, calendar: calendar) else { return }
    // The clock's own time is kept as it was asked for: a time the spring change skips is back the next day.
    (at, zone) = (next, calendar.timeZone.identifier)
  }
}

/// What came of an order: it is time, or a file is there.
nonisolated struct OrderNews: Equatable, Sendable {
  var say: String
  /// The file's name, from outside: data.
  var file: String?
  /// When it was for, if Sosia couldn't tell it then.
  var wasDue: Date?
}

/// A file in a folder an order watches.
nonisolated struct SeenFile: Equatable, Sendable {
  var name: String
  var size: Int
  /// When it was put there or last changed.
  var changed: Date

  static func all(in folder: String) throws -> [SeenFile] {
    let keys: [URLResourceKey] = [.addedToDirectoryDateKey, .contentModificationDateKey, .fileSizeKey]
    return try FileManager.default.contentsOfDirectory(
      at: URL(filePath: folder), includingPropertiesForKeys: keys, options: .skipsHiddenFiles
    ).compactMap { file in
      guard let values = try? file.resourceValues(forKeys: Set(keys)) else { return nil }
      let changed = [values.addedToDirectoryDate, values.contentModificationDate].compactMap { $0 }.max()
      return changed.map { SeenFile(name: file.lastPathComponent, size: values.fileSize ?? 0, changed: $0) }
    }
  }

  /// Still being fetched, by its name.
  var isPart: Bool {
    ["download", "crdownload", "part", "partial", "tmp"].contains((name as NSString).pathExtension.lowercased())
  }
}

/// The owner's standing orders: one JSON file on this Mac, theirs to read and change, and whether they are on.
nonisolated final class OrderBook: Sendable {
  enum Failure: Error { case unreadable, full }
  static let limit = 20
  static let standard = URL.applicationSupportDirectory.appending(path: "Sosia/Standing orders.json")

  let file: URL
  private struct State {
    var isOn: Bool
    /// Each watched file's size when last looked at, by order.
    var sizes: [String: [String: Int]] = [:]
    var sleeper: Task<Void, Never>?
    /// Something changed since the last look began.
    var isWoken = false
  }
  private let state: Mutex<State>
  /// Held for a read and the write that follows it.
  private let filing = Mutex(())
  private let saved: @Sendable (Bool) -> Void
  private let look: @Sendable (String) throws -> [SeenFile]

  init(
    isOn: Bool = false, file: URL = OrderBook.standard,
    look: @escaping @Sendable (String) throws -> [SeenFile] = { try SeenFile.all(in: $0) },
    saved: @escaping @Sendable (Bool) -> Void = { _ in }
  ) {
    (self.file, self.look, self.saved) = (file, look, saved)
    state = Mutex(State(isOn: isOn))
  }

  var isOn: Bool { state.withLock { $0.isOn } }

  func set(_ on: Bool) {
    state.withLock { $0.isOn = on }
    wake()
  }

  private func read() throws(Failure) -> [StandingOrder] {
    guard let data = FileManager.default.contents(atPath: file.path) else {
      if FileManager.default.fileExists(atPath: file.path) { throw .unreadable }
      return []
    }
    guard let all = try? JSONDecoder.orders.decode([StandingOrder].self, from: data) else { throw .unreadable }
    return all
  }

  /// All of them, on or off.
  var written: [StandingOrder] { (try? read()) ?? [] }

  private func change(_ work: (inout [StandingOrder]) throws -> Void) throws {
    try filing.withLock { _ in
      let before = try read()
      var all = before
      try work(&all)
      guard all != before else { return }
      try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      try JSONEncoder.orders.encode(all).write(to: file, options: .atomic)
      try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
  }

  /// The owner pressed Return for it, so they are on from now.
  func add(_ order: StandingOrder) throws {
    try change { all in
      guard all.count < Self.limit else { throw Failure.full }
      all.append(order)
    }
    let turnedOn = state.withLock { state in
      defer { state.isOn = true }
      return !state.isOn
    }
    if turnedOn { saved(true) }
    wake()
  }

  func remove(_ id: String) throws { try change { all in all.removeAll { $0.id == id } } }

  func pause(_ id: String, _ isPaused: Bool, now: Date = .now) throws {
    try change { all in
      guard let index = all.firstIndex(where: { $0.id == id }) else { return }
      all[index].isPaused = isPaused
      // What came while it was paused isn't told.
      all[index].since = now
      if !isPaused, let at = all[index].at, at <= now, all[index].repeats != nil { all[index].move(after: now) }
    }
    wake()
  }

  /// How long a repeated one may be late, as after the Mac slept, and still be worth telling.
  static let lateLimit: TimeInterval = 3_600
  static let toldLimit = 200

  /// What is due now. One that is done with goes from the file; one that repeats waits for its next time.
  func due(_ now: Date = .now) -> [OrderNews] {
    guard isOn else { return [] }
    var news: [OrderNews] = []
    do {
      try change { all in
        all = all.compactMap { order in
          guard !order.isPaused else { return order }
          var order = order
          if order.repeats != nil, let zone = order.zone, zone != TimeZone.current.identifier {
            // The owner has travelled.
            order.move(after: now)
          }
          if let at = order.at {
            guard at <= now else { return order }
            let late = now.timeIntervalSince(at)
            if order.repeats == nil || late < Self.lateLimit {
              news.append(OrderNews(say: order.say, wasDue: late > 90 ? at : nil))
            }
            guard order.repeats != nil else { return nil }
            order.move(after: now)
            return order
          }
          let found = landed(order, now)
          guard let first = found.first else { return order }
          guard order.isEach else {
            news.append(OrderNews(say: order.say, file: first.name))
            return nil
          }
          for file in found {
            news.append(OrderNews(say: order.say, file: file.name))
            order.told = (order.told ?? [:]).merging([file.name: file.changed]) { $1 }
          }
          // Only the latest are remembered one by one; what is older than those is past.
          if let told = order.told, told.count > Self.toldLimit {
            let latest = told.sorted { $0.value > $1.value }.prefix(Self.toldLimit / 2)
            order.told = Dictionary(uniqueKeysWithValues: latest.map { ($0.key, $0.value) })
            order.since = latest.last?.value ?? order.since
          }
          return order
        }
      }
    } catch {
      Logger(subsystem: "app.sosia", category: "orders").error("the standing orders couldn't be read or kept")
      return []
    }
    return news
  }

  /// New files that fit, and have stopped growing: the same size at two looks.
  private func landed(_ order: StandingOrder, _ now: Date) -> [SeenFile] {
    guard let folder = order.folder, let all = try? look(folder) else { return [] }
    let new = all.filter { file in
      file.changed > order.since && !file.isPart
        // The file keeps whole seconds.
        && (order.told?[file.name]).map { file.changed.timeIntervalSince($0) >= 1 } ?? true
        && (order.file.map { file.name.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
          ?? true)
    }
    return state.withLock { state in
      let before = state.sizes[order.id] ?? [:]
      state.sizes[order.id] = Dictionary(new.map { ($0.name, $0.size) }, uniquingKeysWith: { $1 })
      return new.filter { before[$0.name] == $0.size && now.timeIntervalSince($0.changed) >= 2 }
    }
  }

  // MARK: Waiting

  static let fileGap: TimeInterval = 5

  /// How long until the next look. Nil: there is nothing to wait for.
  func pause(_ now: Date = .now) -> TimeInterval? {
    guard isOn else { return nil }
    // It can't be read, or has gone for a moment, as when the owner saves it: looked at again soon.
    guard let all = try? read(), FileManager.default.fileExists(atPath: file.path) else { return 30 }
    return all.filter { !$0.isPaused }.map { order in
      // The clock may be changed, or the Mac sleep: never far off.
      order.at.map { min(max($0.timeIntervalSince(now), 0.2), 30) } ?? Self.fileGap
    }.min()
  }

  /// Runs for as long as the app: waits, looks, and gives the news.
  func run(_ tell: @escaping @Sendable ([OrderNews]) async -> Void) async {
    while !Task.isCancelled {
      state.withLock { $0.isWoken = false }
      let news = due()
      if !news.isEmpty { await tell(news) }
      let gap = pause() ?? 3_600
      let sleeper = Task { _ = try? await Task.sleep(for: .seconds(gap), tolerance: .seconds(min(gap / 5, 2))) }
      let isWoken = state.withLock { state in
        state.sleeper = sleeper
        return state.isWoken
      }
      if isWoken { sleeper.cancel() }
      await withTaskCancellationHandler {
        await sleeper.value
      } onCancel: {
        sleeper.cancel()
      }
    }
  }

  private func wake() {
    state.withLock { state in
      state.isWoken = true
      state.sleeper?.cancel()
    }
  }
}

nonisolated extension JSONDecoder {
  fileprivate static var orders: JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }
}

nonisolated extension JSONEncoder {
  fileprivate static var orders: JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return encoder
  }
}

nonisolated extension SosiaToolHost {
  /// The `when` tool: a standing order made or forgotten, on Return, or the list of them.
  func standing(_ args: ToolArgs) async throws -> ToolResult {
    guard let book = parts.orders, task == nil else { throw Failure("unavailable: there are no standing orders here") }
    guard let action = try args.choice("action", from: ["add", "forget", "list"]) else {
      throw Failure("bad_args: action is add, forget or list")
    }
    if let halt = parts.stop.halted { return .notDone(halt.words) }
    if action == "list" {
      let all = book.written
      guard !all.isEmpty else { return .text("there are none") }
      return .text(
        (book.isOn ? "" : "They are off, in Settings → Memory. ")
          + all.map { "“\($0.say)” \($0.when)" + ($0.isPaused ? " (paused)" : "") }.joined(separator: " | "))
    }
    guard let say = try args.string("say").map(Notebook.oneLine), !say.isEmpty, say.count <= StandingOrder.sayLimit
    else { throw Failure("bad_args: say is required, in \(StandingOrder.sayLimit) characters at most") }
    do {
      if action == "forget" {
        let all = book.written.filter { $0.say.localizedCaseInsensitiveContains(say) }
        guard let order = all.first, all.count == 1 else {
          throw Failure(
            all.isEmpty ? "not_found: no order says that; see list" : "which: several say that; use more words")
        }
        if let no = await refused(
          "when", "Forget “\(order.say)”, \(order.when)?", button: "Forget", reason: "it lasts",
          hash: [action, order.id])
        {
          return no
        }
        try book.remove(order.id)
        return .text("forgotten")
      }
      let order = try order(say, args)
      guard !Scripts.hasHidden(say + (order.file ?? "") + (order.folder ?? "")) else {
        return .error("blocked: there are hidden characters in it")
      }
      let summary =
        (book.isOn ? "" : "Turn on standing orders. ")
        + (try isFromScreen(say, args) ? "From the screen, not from you. " : "") + "Tell you “\(say)” \(order.when)?"
      if let no = await refused(
        "when", summary, button: "Keep", reason: "it lasts",
        hash: [action, say, order.when, order.at?.description ?? "", order.folder ?? ""])
      {
        return no
      }
      try book.add(order)
      return .text("kept in Sosia, not in the Reminders app: Sosia will tell the user \(order.when), asleep or awake")
    } catch OrderBook.Failure.full {
      throw Failure("full: there are \(OrderBook.limit) already; one has to go first")
    } catch OrderBook.Failure.unreadable {
      throw Failure("unreadable: the standing orders' file can't be read; tell the user (Settings → Memory)")
    } catch let failure as Failure {
      throw failure
    } catch let bad as ToolArgs.Bad {
      throw bad
    } catch { throw Failure("unavailable: the standing orders' file couldn't be changed") }
  }

  private func order(_ say: String, _ args: ToolArgs) throws -> StandingOrder {
    var order = StandingOrder(say: say)
    let (at, folder) = (try args.string("at"), try args.string("folder"))
    guard (at == nil) != (folder == nil) else { throw Failure("bad_args: give at, or folder") }
    if let at {
      guard let time = Planner.time(at), !time.isDay else { throw Failure("bad_args: at is YYYY-MM-DDTHH:MM") }
      (order.at, order.repeats) = (time.date, try args.choice("repeats", of: StandingOrder.Repeats.self))
      order.zone = TimeZone.current.identifier
      let isWeekend = order.repeats == .weekdays && Calendar.current.isDateInWeekend(time.date)
      if time.date <= .now || isWeekend {
        guard order.repeats != nil else { throw Failure("bad_args: that time has gone") }
        order.move(after: max(time.date, .now))
      }
    } else if let folder {
      let path = URL(filePath: (folder as NSString).expandingTildeInPath).standardizedFileURL.path
      guard folder.hasPrefix("/") || folder.hasPrefix("~"),
        FileFinder.isShown(
          path + "/x", home: FileManager.default.homeDirectoryForCurrentUser.path)
      else {
        throw Failure("bad_args: folder is a whole path, from / or ~, and not the Library or a hidden one")
      }
      // Looked at now, so that macOS asks for its permission while the owner is here.
      guard (try? SeenFile.all(in: path)) != nil else { throw Failure("not_found: Sosia can't read a folder there") }
      (order.folder, order.isEach) = (path, try args.bool("each") ?? false)
      order.file = try args.string("file").map(Notebook.oneLine).flatMap { $0.isEmpty ? nil : String($0.prefix(80)) }
    }
    return order
  }
}
