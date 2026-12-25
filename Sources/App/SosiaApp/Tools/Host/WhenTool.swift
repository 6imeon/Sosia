import Brain
import Foundation
import Hands

/// Standing orders: the `when` tool (plans 75, 81 and 82).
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
    let from = try args.string("from").map(Notebook.oneLine).flatMap { $0.isEmpty ? nil : $0 }
    if action == "add", let from { return try await watchFor(from, args, book) }
    let device = try args.string("device").map(Notebook.oneLine).flatMap { $0.isEmpty ? nil : $0 }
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
      let order = try device.map { try waitFor($0, say, args) } ?? order(say, args)
      guard !Scripts.hasHidden(say + (order.file ?? "") + (order.folder ?? "")) else {
        return .error("blocked: there are hidden characters in it")
      }
      let summary =
        (book.isOn ? "" : "Turn on standing orders. ")
        + (try isFromScreen(say, args) ? "From the screen, not from you. " : "") + "Tell you “\(say)” \(order.when)?"
      if let no = await refused(
        "when", summary, button: "Keep", reason: "it lasts",
        hash: [action, say, order.when, order.at?.description ?? "", order.folder ?? "", order.home?.id ?? ""])
      {
        return no
      }
      try book.add(order)
      if let home = order.home {
        let isSo = order.isArmed != true
        return .text(
          "kept: Sosia will tell the user \(order.when), asleep or awake, while Home Assistant can be reached. You needn't look or wait."
            + (isSo ? " \(home.name) is so already, so it counts from the next time: say so." : ""))
      }
      return .text("kept in Sosia, not in the Reminders app: Sosia will tell the user \(order.when), asleep or awake")
    } catch OrderBook.Failure.full {
      throw Failure("full: there are \(OrderBook.limit) already; one has to go first")
    } catch OrderBook.Failure.unreadable {
      throw Failure("unreadable: the standing orders' file can't be read; tell the user (Settings → Memory)")
    } catch let failure as Failure {
      throw failure
    } catch let bad as ToolArgs.Bad {
      throw bad
    } catch let refusal as HomeRefusal {
      // It may repeat a device's name.
      pasted(refusal.words)
      return .error(refusal.words)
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

  /// `when` with a thing in the owner's home (plan 82): told when it becomes so, until then nothing is asked of anybody.
  private func waitFor(_ device: String, _ say: String, _ args: ToolArgs) throws -> StandingOrder {
    let setting = parts.doors.current.home
    guard setting.inUse != nil else {
      throw Failure("off: the user hasn't turned on their home; they can in Connectors, from Sosia's menu")
    }
    guard case .on = parts.home.status() else { throw Failure(Self.homeAway(parts.home.status())) }
    let all = parts.home.now().shown(without: setting.leftOutIDs)
    let thing = try HomeOrder.choose([device], room: try args.string("room"), kinds: [], from: all)[0]
    let wait = try HomeWait(
      thing, becomes: try args.string("becomes"), above: try args.number("above"), below: try args.number("below"),
      minutes: try args.number("minutes"))
    var order = StandingOrder(say: say, home: wait)
    order.isEach = try args.bool("each") ?? false
    order.isArmed = wait.isSo(thing) == false
    return order
  }

  /// `when` with somebody's name (plan 81): each message of theirs is told until it is forgotten.
  private func watchFor(_ from: String, _ args: ToolArgs, _ book: OrderBook) async throws -> ToolResult {
    guard from.count <= 60, !PersonName.words(from).isEmpty else {
      throw Failure("bad_args: from is a name, as the app shows it")
    }
    var order = StandingOrder(say: "\(from) messaged you", from: from)
    var note = ""
    if let name = try args.string("app").map(Notebook.oneLine), !name.isEmpty {
      if let app = MessageWatch.running(name) {
        if let bundle = app.bundleID, parts.excluded().contains(bundle) {
          return .error("blocked: Sosia doesn't look in \(app.name)")
        }
        order.app = PersonName.shown(app.name)
        let titles = await window(of: app).map { PersonInWindow.rows(of: from, in: $0).map(\.title) }
        if PersonInWindow.only(from, of: titles ?? []) == nil {
          if let titles, !titles.isEmpty { throw PersonInWindow.which(from, of: titles) }
          note =
            titles == nil
            ? " \(app.name) has no window Sosia can read now, so until it has, only its notifications tell: tell the user."
            : " There is no chat with \(from) in its list now, so until there is, only its notifications tell: tell the user."
        }
      } else {
        order.app = name
        note = " \(name) isn't open now, and Sosia can only notice while it is: tell the user."
      }
    } else {
      note =
        " No app was named, so Sosia goes by notifications alone: with those off, muted or in a Focus it can't notice. Tell the "
        + "user that naming the app makes it look in the app's own window too."
    }
    guard !Scripts.hasHidden(from + (order.app ?? "")) else {
      return .error("blocked: there are hidden characters in it")
    }
    guard
      !book.written.contains(where: {
        $0.from.map(PersonName.words) == PersonName.words(from)
          && ($0.app == nil && order.app == nil || $0.app == order.app)
          && !$0.isPaused
      })
    else { return .text("already kept: Sosia tells the user \(order.when)") }
    let looks = order.app.map { "looks at notifications, and at \($0)'s window" } ?? "looks at notifications"
    let summary =
      (book.isOn ? "" : "Turn on standing orders. ")
      + (try isFromScreen(from, args) ? "From the screen, not from you. " : "")
      + "Tell you \(order.when)? Sosia \(looks) for that name. Your model gets the message too, when you next talk to it."
    if let no = await refused(
      "when", summary, button: "Keep", reason: "it lasts", hash: ["add", "from", from, order.app ?? ""])
    {
      return no
    }
    try book.add(order)
    return .text(
      "kept: Sosia will tell the user \(order.when), asleep or awake, until they say to forget it. You needn't look or wait."
        + note)
  }
}
