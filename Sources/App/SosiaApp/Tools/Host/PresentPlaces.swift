import AXKit
import Brain
import Eyes
import Foundation
import Hands
import Safety

/// From one product to another while Sosia presents (plan 112): each in a tab or window of its own, found again as it was left.
/// Only tabs that the presentation opened are ever shown, never one of the owner's.
nonisolated extension SosiaToolHost {
  private var tabWays: TabWays { parts.tabWays ?? TabWays() }

  private static let pageWait: Duration = .seconds(12)
  /// A new tab has another key than the one before it. A browser that doesn't list its tabs is believed after this.
  private static let tabWait: Duration = .seconds(3)
  private static let showWait: Duration = .seconds(2)
  private static let step: Duration = .milliseconds(200)

  /// Which of the places is in front now.
  func placeNow() async -> Int? {
    guard let desk = parts.present, let stage = desk.stage.current, let app = parts.frontWindow() else { return nil }
    let isBrowser = isBrowser(app)
    guard stage.allows(app) else { return nil }
    return stage.index(of: app, isBrowser: isBrowser, address: isBrowser ? await desk.window(app).address : nil)
  }

  private func isBrowser(_ app: AppInfo) -> Bool { Browsers.isOne(app.bundleID ?? "") }

  /// The tab in front is where its place is found again, also when a link opened it.
  private func keepTab() async -> Int? {
    guard let desk = parts.present, let at = await placeNow(), let app = parts.frontWindow(), isBrowser(app) else {
      return await placeNow()
    }
    if let tab = await tabWays.tabs(app)?.tabs.first(where: \.isInFront) {
      desk.keep(.init(app: app, key: tab.key), at)
    }
    return at
  }

  /// To a place, as it was left; opened when it isn't there yet. With `then`, once it says that: a product that was behind may
  /// not know yet what was done in the other, so its page is loaded again. `open`: opens a page or an app.
  func goTo(_ step: ShowStep, open: (ShowStep) async -> ShowRun.Went) async throws -> ShowRun.Went {
    guard let desk = parts.present, let stage = desk.stage.current,
      let at = step.fields["to"].flatMap(stage.index(named:))
    else { return .trouble("that isn't in this presentation") }
    if let halt = parts.stop.halted { return halt == .userTookOver ? .cut : .trouble(halt.words) }
    let start = ContinuousClock.now
    let place = stage.places[at]
    let was = await keepTab()
    var isNew = false
    var isThere = was == at && desk.isOpen(at)
    if !isThere { isThere = await showTab(of: at, desk) }
    if !isThere {
      let app = parts.frontWindow()
      let before = if let app, isBrowser(app) { await tabWays.tabs(app) } else { nil as TabsNow? }
      let page = place.sites == nil ? nil : place.homePage
      let went = await open(
        ShowStep(
          fields: ["do": "open", "app": place.app].merging(page.map { ["url": $0.absoluteString] } ?? [:]) { $1 }))
      guard went == .done else { return went }
      isNew = true
      desk.opened(at)
      _ = await keepTab()
      // Safari has no row of tabs until there are two: the page before got its key only now.
      if let was, desk.tab(was) == nil, let before, let app, let now = await tabWays.tabs(app) {
        let others = now.tabs.filter { $0.key > before.newest && !$0.isInFront }
        if others.count == 1 { desk.keep(.init(app: app, key: others[0].key), was) }
      }
    }
    let went = await settles(on: at, step.fields["then"], place, isNew: isNew)
    await parts.log.write(
      ActionLogEntry(
        kind: "tool", tool: "present", action: "go", app: parts.frontWindow()?.bundleID,
        result: went == .done ? (isNew ? "opened" : "shown") : "failed",
        ms: (ContinuousClock.now - start).wholeMilliseconds))
    return went
  }

  /// Shows the tab a place was left in. False: there is none, or it shows something else now.
  private func showTab(of at: Int, _ desk: ShowDesk) async -> Bool {
    guard let tab = desk.tab(at) else { return false }
    guard await tabWays.show(tab.key, tab.app) else {
      desk.forget(at)
      return false
    }
    if parts.frontWindow()?.pid != tab.app.pid { await Self.bringForward(tab.app) }
    let end = ContinuousClock.now + Self.showWait
    while .now < end, !Task.isCancelled, parts.stop.halted == nil {
      if await placeNow() == at { return true }
      try? await Task.sleep(for: Self.step)
    }
    desk.forget(at)
    return false
  }

  /// Waits for its words. A page that hasn't got them is loaded again, twice at most.
  private func settles(on at: Int, _ then: String?, _ place: ShowStage.Place, isNew: Bool) async -> ShowRun.Went {
    let isPage = place.sites != nil
    // Opened behind the title, what it showed wasn't said: a sign-in is found when somebody goes there.
    guard then != nil || isPage && (isNew || parts.present?.isSignedIn(at) == false) else { return .done }
    var (loads, next) = (2, ContinuousClock.now + tabWays.stale)
    while !Task.isCancelled {
      if let halt = parts.stop.halted { return halt == .userTookOver ? .cut : .trouble(halt.words) }
      if let app = parts.frontWindow(), let seen = await seen(app) {
        if let then {
          if !ControlFinder(seen).saying(then).isEmpty { return done(at) }
        } else if !seen.nodes.contains(where: \.isSecure) {
          return done(at)
        }
        if seen.nodes.contains(where: \.isSecure) { return .trouble("\(place.label) \(ShowRun.signIn)") }
      }
      if .now > next {
        guard isPage, loads > 0, await placeNow() == at, let app = parts.frontWindow(), await tabWays.reload(app) else {
          return then.map { .trouble("“\($0)” \(ShowRun.absent)") } ?? .done
        }
        loads -= 1
        next = .now + tabWays.stale
      }
      try? await Task.sleep(for: Self.step)
    }
    return .cut
  }

  private func done(_ at: Int) -> ShowRun.Went {
    parts.present?.signedIn(at)
    return .done
  }

  /// What the page in front has, by role and words as a step names them. Only of what is on its stage.
  func pageWords() async -> [String] {
    guard let app = parts.frontWindow(), let seen = await seen(app) else { return [] }
    var lines: [String] = []
    for node in seen.nodes {
      guard !node.isSecure,
        let words = node.label ?? (node.axRole == "AXStaticText" ? node.value : nil), !words.isEmpty
      else { continue }
      let line =
        "\(SnapshotFormatter.role(node.axRole, subrole: node.axSubrole)): \(words)"
        + (node.flags.contains(.disabled) ? " (greyed out)" : "")
      if !lines.contains(line) { lines.append(line) }
    }
    return lines
  }

  private func seen(_ app: AppInfo) async -> UISnapshot? {
    if let peek = parts.peek { return await peek(app) }
    return try? await look(app, isWhole: true)
  }

  /// Opens a page of a place in a tab of its own, and waits until that is what is in front.
  func openPage(_ step: ShowStep, mayOpen: Bool) async throws -> ShowRun.Went {
    let stage = parts.present?.stage.current
    let wanted = step.url.flatMap { stage?.index(of: $0, in: nil) }
    var before: Int?
    if let app = parts.frontWindow(), isBrowser(app) {
      before = await tabWays.tabs(app)?.tabs.first(where: \.isInFront)?.key
    }
    var arguments: [String: JSONValue] = ["because": "user", "url": .string(step.fields["url"] ?? "")]
    if let app = step.fields["app"] { arguments["app"] = .string(app) }
    let built = try await self.step(
      "open", ToolArgs(.object(arguments), known: ToolSchemas.argumentNames["open"] ?? []))
    let result = await perform(built, approved: mayOpen)
    if parts.stop.halted == .userTookOver { return .cut }
    if result.endsBatch || result.isError, case .text(let words)? = result.content.first {
      return .trouble(Self.plainTrouble(words))
    }
    // It is there once its address is the right one of the places, and there is something on it. The page that was there before
    // may be of the same place, so a new tab is waited for too.
    let start = ContinuousClock.now
    var why = ShowRun.unopened
    while ContinuousClock.now - start < Self.pageWait, !Task.isCancelled, parts.stop.halted == nil {
      if let app = parts.frontWindow() {
        if let refusal = await stageRefusal(in: app) {
          why = Self.plainTrouble(refusal)
        } else if await isNewTab(app, since: before, start), await placeNow() == wanted,
          let nodes = (try? await look(app))?.nodes,
          nodes.contains(where: { $0.axRole == "AXWebArea" || $0.label != nil })
        {
          // With words to look for, it is the page that was meant, whatever it asks for.
          if step.fields["then"] == nil, let wanted, nodes.contains(where: \.isSecure) {
            return .trouble("\(stage?.places[wanted].label ?? "it") \(ShowRun.signIn)")
          }
          return .done
        }
      }
      try? await Task.sleep(for: Self.step)
    }
    return parts.stop.halted == nil ? .trouble(why) : .cut
  }

  /// A page the script opens by its address takes the place of the one before: that tab is closed, as Sosia opened it.
  func startsOver(_ step: ShowStep) async {
    guard let desk = parts.present, let at = step.url.flatMap({ desk.stage.current?.index(of: $0, in: nil) }) else {
      return
    }
    desk.forget(at)
    desk.opened(at)
    _ = await keepTab()
    await closeOldTabs()
  }

  private func isNewTab(_ app: AppInfo, since before: Int?, _ start: ContinuousClock.Instant) async -> Bool {
    guard let before, ContinuousClock.now - start < Self.tabWait,
      let front = await tabWays.tabs(app)?.tabs.first(where: \.isInFront)
    else { return true }
    return front.key != before
  }

  /// The tabs an earlier run left are closed once this one has its own: those it opened itself, that the owner never used.
  func closeOldTabs() async {
    guard let desk = parts.present else { return }
    for old in desk.takeOld() {
      guard !Task.isCancelled else { return }
      _ = await readTabs(old.app)
      guard let tab = parts.openedTabs.of(nil).first(where: { $0.key == old.key && $0.app.pid == old.app.pid }),
        tab.purpose == .stays
      else { continue }
      _ = await close(tab)
    }
  }
}
