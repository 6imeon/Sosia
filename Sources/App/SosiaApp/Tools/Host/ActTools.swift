import AXKit
import AppKit
import CoreGraphics
import Foundation
import Hands
import Safety

/// Acting in an app: what each acting tool would do. Nothing here acts: that is the gate's, in `Gate.swift`.
nonisolated extension SosiaToolHost {
  /// One acting step, with everything the gate and the log need to know about it.
  struct Step: Sendable {
    var tool: String
    var action: String?
    var kind: ActionKind
    var facts: TargetFacts
    var app: AppInfo?
    var id: ElementID?
    /// Quartz: where the confirm row goes.
    var frame: CGRect?
    var because: Provenance
    /// What an approval is bound to: tool, element or point, action and value.
    var hashParts: [String]
    var typed: String?
    /// Quartz: where the ghost pointer goes before the step acts; nil for steps with no place (keys, menus, apps).
    var aim: CGPoint?
    /// Quartz: where a drag ends.
    var drop: CGPoint? = nil
    /// Quartz: other places it touches, for what the owner said never to touch (plan 97).
    var touches: [CGPoint] = []
    /// The step presses what it aims at, so the pointer shows a press and a ripple there.
    var presses = false
    /// A background task's text or keys that the owner's words don't back: why the owner is asked first (plan 40).
    var unbacked: String? = nil
    /// How to do it in an app that stays behind the owner's (plan 76); nil for steps that need theirs in front.
    var behind: (@Sendable () async throws(HandsError) -> StepResult)? = nil
    /// It is being done that way now.
    var isBehind = false
    /// The app an `open` step opens or opens in: it may not be running yet, so it isn't `app`.
    var opens: (bundleID: String, name: String)? = nil
    /// A task's step: how long it waited for its turn, and where it is done, for the log.
    var waited: Duration? = nil
    var place: String? = nil
    /// The same thing goes on in the next call, which looks for itself: nothing is waited for or looked at after it
    /// (plan 98).
    var isFollowed = false
    /// A message's step the owner already said yes to (`ask_confirm`): the chat as it was in the question (plan 80).
    var chat: ChatView? = nil
    /// The page is opened only to find something out: its tab goes when that is done (plan 109).
    var isForLooking = false
    var run: @Sendable () async throws(HandsError) -> StepResult

    /// It goes to whatever has the keyboard.
    var writes: Bool {
      switch kind {
      case .type, .key, .keys: true
      default: false
      }
    }

    /// The step as the rules judge it.
    var proposed: ProposedAction { ProposedAction(kind, target: facts, because: because) }
  }

  func step(_ tool: String, _ args: ToolArgs) async throws -> Step {
    let unbacked = try ownerWordsGap(tool, args) ?? taskKeysGap(tool, args)
    let hands = try await readyHands()
    var built: Step
    switch tool {
    case "ui_act": built = try await uiAct(args, hands)
    case "click": built = try await click(args, hands)
    case "type": built = try await type(args, hands)
    case "key": built = try await key(args, hands)
    case "open": built = try await open(args, hands)
    case "scroll": built = try await scroll(args, hands)
    case "media": built = try await media(args, hands)
    default: throw Failure("unknown_tool: \(tool)")
    }
    built.unbacked = unbacked
    if RiskRules.sendsAsTyped(built.proposed) { throw Failure(Self.sendApart) }
    return built
  }

  static let sendApart =
    "one_at_a_time: a new line sends the message there. Type it with no new line, then send it with key return, so Sosia "
    + "can look at the chat again first"

  /// Hands, when Sosia may act: it can make input events, has Accessibility, and can notice the user's own input.
  func readyHands() async throws -> Hands {
    guard let hands = parts.hands else {
      throw Failure("unavailable: Sosia can't use the mouse or keyboard here; ask the user to do this step")
    }
    guard AXIsProcessTrusted() else {
      await need(.accessibility)
      throw Failure("not_trusted: Sosia doesn't have Accessibility permission yet; the user has been asked for it")
    }
    // Without the input tap, Sosia couldn't tell that the user had taken over (SPEC §11).
    guard parts.canWatch() else {
      throw Failure(
        "unavailable: Sosia can't notice the user's mouse and keyboard, so it doesn't act; ask the user to do this "
          + "step, and to look at the permissions in Settings, This Mac")
    }
    return hands
  }

  private static let verbs: Set<String> = [
    "press", "confirm", "show_menu", "pick", "set_value", "focus", "select", "expand", "collapse", "raise",
    "increment", "decrement", "cancel", "menu",
  ]

  /// The `ui_act` verbs that press their control, as a click would.
  static let pressVerbs: Set<String> = [
    "press", "confirm", "show_menu", "pick", "select", "expand", "collapse", "increment", "decrement", "cancel",
  ]

  /// Those that work in an app behind the owner's: none opens a menu or brings a window up.
  static let behindVerbs: Set<String> = [
    "press", "confirm", "set_value", "select", "expand", "collapse", "increment", "decrement", "cancel",
  ]

  static let menuRoles: Set<String> = [
    "AXPopUpButton", "AXMenuButton", "AXMenuBarItem", "AXMenuItem", "AXComboBox",
  ]

  static func middle(of frame: CGRect?) -> CGPoint? { frame.map { CGPoint(x: $0.midX, y: $0.midY) } }

  private func uiAct(_ args: ToolArgs, _ hands: Hands) async throws -> Step {
    guard let verb = try args.choice("action", from: Self.verbs) else { throw Failure("bad_args: action is required") }
    let because = try args.because()
    if verb == "menu" {
      guard let path = try args.strings("path"), !path.isEmpty else {
        throw Failure("bad_args: action=menu needs a path")
      }
      let app = try frontApp()
      return Step(
        tool: "ui_act", action: verb, kind: .menu(path: path),
        facts: TargetFacts(bundleID: app.bundleID, appName: app.name, label: path.last), app: app,
        because: because, hashParts: ["ui_act", "menu", app.bundleID ?? app.name] + path
      ) { () throws(HandsError) in try await hands.menu(path, in: app) }
    }
    guard let id = try args.id() else { throw Failure("bad_args: id is required") }
    let value = try args.string("value")
    if verb == "set_value", value == nil { throw Failure("bad_args: set_value needs a value") }
    guard let action = UIAction(verb: verb, value: value) else { throw Failure("bad_args: unknown action \(verb)") }
    let (facts, app, frame) = try await hands.facts(of: id)
    let act: @Sendable () async throws(HandsError) -> StepResult = { () throws(HandsError) in
      if verb == "set_value", let value { self.willType(value, in: app) }
      return try await hands.act(id, action)
    }
    return Step(
      tool: "ui_act", action: verb, kind: verb == "set_value" ? .setValue(value ?? "") : .element(verb: verb),
      facts: facts, app: app, id: id, frame: frame, because: because,
      hashParts: ["ui_act", id.description, verb, value ?? ""], typed: value, aim: Self.middle(of: frame),
      presses: Self.pressVerbs.contains(verb),
      // One that opens a menu would open it over the owner's window.
      behind: Self.behindVerbs.contains(verb) && !Self.menuRoles.contains(facts.role ?? "") ? act : nil, run: act)
  }

  private func willType(_ text: String, in app: AppInfo) {
    guard let task, CodingRecipe.tool(in: app.bundleID) == .codex else { return }
    parts.conversations?.willType(text, by: task.job)
  }

  private func click(_ args: ToolArgs, _ hands: Hands) async throws -> Step {
    let because = try args.because()
    let buttonName = try args.choice("button", from: ["left", "right", "middle"], default: "left") ?? "left"
    let button = MouseButton(rawValue: buttonName) ?? .left
    let count = try args.int("count", in: 1...3, default: 1)
    var modifiers: Set<KeyModifier> = []
    for name in try args.strings("modifiers") ?? [] {
      guard let modifier = KeyModifier(rawValue: name) else { throw Failure("bad_args: unknown modifier \(name)") }
      modifiers.insert(modifier)
    }
    var target = try await pointer(args, hands)
    var dragTo: CGPoint?
    var kind = ActionKind.click(count: count, button: buttonName)
    // A drag to one place, or through several in a smooth line (plan 97): judged by where it begins and ends.
    let through = try args.pairs("path", count: 1...Self.pathLimit)
    guard through == nil || (!args.has("drag_to") && plainDrag(button, count, modifiers)) else {
      throw Failure("bad_args: path is a plain drag of its own; give it without drag_to, button, count or modifiers")
    }
    let stops = try (through ?? args.pair("drag_to").map { [$0] } ?? []).map { stop in
      let place = Geometry.toQuartz(stop, on: target.display)
      guard target.display.frame.contains(place) else {
        throw Failure("bad_args: \(through == nil ? "drag_to" : "path") is off display \(target.display.number)")
      }
      return place
    }
    let path = through.map { _ in
      StrokePath.walked(StrokePath.thinned(StrokePath.smooth(through: [target.at] + stops)))
    }
    if let drop = stops.last {
      dragTo = drop
      // The drop target is checked too: a drag onto the Bin deletes.
      var dropFacts = await hands.facts(at: drop).facts
      dropFacts.onWhiteboardCanvas = onWhiteboardCanvas(drop, dropFacts, in: target.app)
      kind = .drag(to: dropFacts)
    }
    // Only a plain press at a point: an id's facts aren't read up to the control around them, and ⌘-click or a
    // right-click can open a link or a menu.
    let plain = target.id == nil && modifiers.isEmpty && button == .left && count <= 2
    target.facts.onWhiteboardCanvas = plain && onWhiteboardCanvas(target.at, target.facts, in: target.app)
    if case .drag(var to) = kind, !plain {
      to.onWhiteboardCanvas = false
      kind = .drag(to: to)
    }
    // Let go on the control it began on, a drag is a press of that control, and is judged as one.
    if case .drag(let to) = kind, to == target.facts, Hands.controlRoles.contains(to.role ?? "") {
      kind = .click(count: 1, button: buttonName)
    }
    let (at, held, to, way) = (target.at, modifiers, dragTo, path)
    let place = target.id?.description ?? "\(Int(at.x)),\(Int(at.y))"
    let mods = modifiers.sorted().map(\.rawValue).joined(separator: "+")
    return Step(
      tool: "click", action: dragTo == nil ? "click" : "drag", kind: kind, facts: target.facts, app: target.app,
      id: target.id, frame: target.frame, because: because,
      hashParts: [
        "click", place, buttonName, String(count), mods,
        stops.map { "\(Int($0.x)),\(Int($0.y))" }.joined(separator: " "),
      ],
      aim: at, drop: dragTo, presses: true
    ) { () throws(HandsError) in
      try await hands.click(at: at, button: button, count: count, modifiers: held, dragTo: to, along: way)
    }
  }

  /// The most places one drag goes through.
  static let pathLimit = 200

  private func plainDrag(_ button: MouseButton, _ count: Int, _ modifiers: Set<KeyModifier>) -> Bool {
    button == .left && count == 1 && modifiers.isEmpty
  }

  /// Whether a press at `point` lands on the drawing of a whiteboard Sosia knows: on its drawable canvas as the
  /// latest look saw it, in `app`'s window on top there, and not on a control such as a menu item or a panel's
  /// button. ⌘Z takes back whatever a click or drag does there (plan 39's owner test).
  func onWhiteboardCanvas(_ point: CGPoint, _ facts: TargetFacts, in app: AppInfo?) -> Bool {
    guard let app, !Hands.controlRoles.contains(facts.role ?? ""),
      let snapshot = state.withLock({ $0.latest }), snapshot.app.pid == app.pid,
      let driver = Whiteboards.driver(for: Whiteboards.window(in: snapshot)),
      let canvas = Whiteboards.canvas(in: snapshot)
    else { return false }
    return Whiteboards.drawable(canvas, driver.insets).contains(point) && WindowOwner.at(point)?.pid == app.pid
  }

  private func type(_ args: ToolArgs, _ hands: Hands) async throws -> Step {
    let text = try args.requiredString("text")
    guard text.count <= 4000 else { throw Failure("bad_args: text is over 4000 characters") }
    // A Tab would move the focus to a field nobody checked, perhaps a password field.
    guard !text.contains("\t") else {
      throw Failure("bad_args: type can't send Tab; use key tab, then type into the next field on its own")
    }
    let because = try args.because()
    let into = try args.id("into")
    let facts: TargetFacts
    let app: AppInfo
    var frame: CGRect?
    if let into {
      (facts, app, frame) = try await hands.facts(of: into)
    } else {
      app = try frontApp()
      facts = await hands.focusedFacts(in: app)
    }
    let behind: @Sendable () async throws(HandsError) -> StepResult = { () throws(HandsError) in
      self.willType(text, in: app)
      return try await hands.typeBehind(text, in: app, into: into)
    }
    return Step(
      tool: "type", kind: .type(text), facts: facts, app: app, id: into, frame: frame, because: because,
      hashParts: ["type", into?.description ?? "focused", app.bundleID ?? app.name, text], typed: text,
      aim: Self.middle(of: frame),
      behind: text.contains(where: \.isNewline) ? nil : behind
    ) { () throws(HandsError) in
      self.willType(text, in: app)
      return try await hands.type(text, in: app, into: into)
    }
  }

  private func key(_ args: ToolArgs, _ hands: Hands) async throws -> Step {
    if let sequence = try args.strings("sequence") { return try await keys(sequence, args, hands) }
    let keys = try args.requiredString("keys")
    let chord = try Self.chord(keys)
    let times = try args.int("repeat", in: 1...20, default: 1)
    let because = try args.because()
    let app = try frontApp()
    let facts = await hands.focusedFacts(in: app)
    return Step(
      tool: "key", action: chord.description, kind: .key(chord), facts: facts, app: app, because: because,
      hashParts: ["key", app.bundleID ?? app.name, chord.description, String(times)]
    ) { () throws(HandsError) in
      let result = try await hands.key(chord, times: times, in: app)
      self.pressed([chord], in: app.pid)
      return result
    }
  }

  /// Keys Sosia pressed. ⌘A then Delete in the app being drawn in most likely took everything away, Sosia's
  /// diagram too, so the next diagram call counts the drawing as gone unless it reads a label (plan 39): otherwise
  /// Sosia would draw arrows to boxes that are gone. Any other step in between breaks the pair (`perform`).
  private func pressed(_ chords: [KeyChord], in pid: pid_t) {
    state.withLock { state in
      for chord in chords {
        let previous = state.lastKey.flatMap { $0.pid == pid ? $0.chord : nil }
        if Whiteboards.clearsAll(previous, then: chord), state.whiteboard?.pid == pid {
          state.whiteboardKeysCleared = true
        }
        state.lastKey = (pid, chord)
      }
    }
  }

  /// The most keys in one sequence.
  static let sequenceLimit = 20

  static func chord(_ keys: String) throws -> KeyChord {
    do { return try KeyChord.parse(keys) } catch { throw Failure("bad_args: \(keys) isn't a key Sosia knows") }
  }

  /// Keys pressed in order in one step, such as a game's moves (plan 16). A key that would ask first can't hide
  /// in a sequence: the model sends it on its own, so the confirm row names just that key.
  private func keys(_ sequence: [String], _ args: ToolArgs, _ hands: Hands) async throws -> Step {
    guard !args.has("keys"), !args.has("repeat") else {
      throw Failure("bad_args: give either keys (with repeat) or sequence, not both")
    }
    guard (1...Self.sequenceLimit).contains(sequence.count) else {
      throw Failure("bad_args: a sequence has 1 to \(Self.sequenceLimit) keys")
    }
    let chords = try sequence.map(Self.chord)
    let because = try args.because()
    let app = try frontApp()
    let facts = await hands.focusedFacts(in: app)
    let kind = ActionKind.keys(chords)
    // Checked here as well as at the gate, so a sequence the rules would ask about is refused: the confirm row
    // could only name one key of it. A task's character keys its owner didn't ask for are asked about at the gate,
    // the row naming every key (plan 40).
    switch RiskRules.evaluate(ProposedAction(kind, target: facts, because: because), safetyContext()) {
    case .allow: break
    case .block(let reason): throw Failure(reason.hasPrefix("one_at_a_time") ? reason : "blocked: \(reason)")
    case .confirm:
      throw Failure(
        "one_at_a_time: that sequence would ask the user first (a key in it, or because it came from the screen); "
          + "send its keys one at a time with keys")
    }
    let names = chords.map(\.description)
    return Step(
      tool: "key", action: names.joined(separator: " "), kind: kind, facts: facts, app: app, because: because,
      hashParts: ["key", app.bundleID ?? app.name] + names
    ) { () throws(HandsError) in
      var result = try await hands.keys(chords, gap: self.parts.pace.current.keyGap, in: app)
      self.pressed(chords, in: app.pid)
      result.said = chords.count == 1 ? "pressed 1 key" : "pressed \(chords.count) keys"
      return result
    }
  }

  private func open(_ args: ToolArgs, _ hands: Hands) async throws -> Step {
    let because = try args.because()
    let appName = try args.string("app")
    let appURL = appName.flatMap(hands.launcher.find)
    if let appName, appURL == nil { throw Failure("not_found: no app called \(appName)") }
    let bundleID = appURL.flatMap { Bundle(url: $0)?.bundleIdentifier }
    // Where its window goes (plan 28): the display asked for, else the one Sosia is limited to, on the screen's
    // visible part. A window the owner already had open moves only when they named a display.
    let asked = try args.display()
    let screen = try openingScreen(asked)
    let visible = screen.map { parts.screenDetails.current[$0.id]?.visible ?? $0.frame }
    let placeOpened: @Sendable (AppInfo, _ wasOpen: Bool) async throws(HandsError) -> String? = { app, wasOpen in
      guard let screen, let visible, asked > 0 || !wasOpen else { return nil }
      let frame = try await hands.placeWindow(of: app) { WindowPlacement.frame(for: $0, in: visible) }
      return Self.placed(frame, on: screen)
    }
    if let text = try args.string("url") {
      // Checked by the rules before anything opens; an address that won't parse never gets this far.
      let url = URL(string: text)
      // The app that will show the link, so its window can be moved, and whether it was already open.
      let openerID = (appURL ?? url.flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) })
        .flatMap { Bundle(url: $0)?.bundleIdentifier }
      let openerWasOpen = openerID.flatMap(Apps.running(named:)) != nil
      // In front, or behind the owner's app (plan 76).
      let show: @Sendable (_ behind: Bool) async throws(HandsError) -> StepResult = { behind async throws(HandsError) in
        guard let url else { throw .failed("that address isn't valid") }
        let start = ContinuousClock.now
        try await hands.open(url: url, with: appURL, behind: behind)
        self.opened(url)
        guard screen != nil, let app = await Self.running(openerID) else {
          return StepResult(via: .launch, changed: nil, elapsed: .now - start)
        }
        let said = try await placeOpened(app, openerWasOpen)
        return StepResult(via: .launch, changed: nil, elapsed: .now - start, said: said)
      }
      let isForLooking = try args.bool("just_look") ?? false
      var step = Step(
        tool: "open", action: "url", kind: .open(app: appName, url: text),
        facts: TargetFacts(bundleID: bundleID, appName: appName), because: because,
        hashParts: ["open", text, bundleID ?? "", screen.map { String($0.number) } ?? ""],
        behind: { () throws(HandsError) in try await show(true) }, opens: openerID.map { ($0, appName ?? $0) }
      ) { () throws(HandsError) in try await show(false) }
      step.isForLooking = isForLooking
      return step
    }
    guard let appName, let appURL else { throw Failure("bad_args: give app or url") }
    let wasOpen = bundleID.flatMap(Apps.running(named:)) != nil
    let show: @Sendable (_ behind: Bool) async throws(HandsError) -> StepResult = { behind async throws(HandsError) in
      let start = ContinuousClock.now
      let app = try await hands.open(app: appURL, behind: behind)
      let said = try await placeOpened(app, wasOpen)
      return StepResult(via: .launch, changed: nil, elapsed: .now - start, said: said)
    }
    return Step(
      tool: "open", action: "app", kind: .open(app: appName, url: nil),
      facts: TargetFacts(bundleID: bundleID, appName: appName), because: because,
      hashParts: ["open", appURL.path, screen.map { String($0.number) } ?? ""],
      behind: { () throws(HandsError) in try await show(true) }, opens: bundleID.map { ($0, appName) }
    ) { () throws(HandsError) in try await show(false) }
  }

  /// The running app with `bundleID`, waiting up to 3 s for a link's app to start. A cancelled step stops waiting.
  private static func running(_ bundleID: String?) async -> AppInfo? {
    guard let bundleID else { return nil }
    let deadline = ContinuousClock.now + .seconds(3)
    while ContinuousClock.now < deadline {
      if let app = Apps.running(named: bundleID) { return app }
      do { try await Task.sleep(for: .milliseconds(150)) } catch { return nil }
    }
    return nil
  }

  /// Play, pause, skip or check a music app through its own commands, which never toggle (plan 14).
  private func media(_ args: ToolArgs, _ hands: Hands) async throws -> Step {
    let because = try args.because()
    let request = try Self.mediaRequest(args, running: \.isRunning)
    return Step(
      tool: "media", action: request.action.rawValue,
      kind: .media(action: request.action.rawValue, start: request.start),
      facts: TargetFacts(bundleID: request.app.bundleID, appName: request.app.name), because: because,
      hashParts: ["media", request.action.rawValue, request.app.bundleID, request.start ?? ""]
    ) { () throws(HandsError) in try await hands.media(request) }
  }

  /// The music app and command a `media` call names. A URI means Spotify and a playlist's name means Music, and
  /// both only start playing; with neither, the app named, or else the open one that is playing, Spotify first.
  static func mediaRequest(_ args: ToolArgs, running: (MediaApp) -> Bool) throws -> MediaRequest {
    guard
      let action = try args.choice("action", from: Set(MediaAction.allCases.map(\.rawValue)))
        .flatMap(MediaAction.init(rawValue:))
    else { throw Failure("bad_args: action is required") }
    let named = try args.choice("app", from: Set(MediaApp.allCases.map(\.rawValue))).flatMap(MediaApp.init(rawValue:))
    let uri = try args.string("uri")
    let playlist = try args.string("playlist")?.trimmingCharacters(in: .whitespacesAndNewlines)
    switch (uri, playlist) {
    case (_?, _?): throw Failure("bad_args: give uri or playlist, not both")
    case (let uri?, nil):
      guard action == .play else { throw Failure("bad_args: uri is only for play") }
      guard named != .music else { throw Failure("bad_args: uri is for Spotify; use playlist for Music") }
      guard let checked = MediaControl.spotifyURI(uri) else {
        throw Failure("bad_args: uri must be a spotify: URI or an open.spotify.com link")
      }
      return MediaRequest(.play, in: .spotify, start: checked)
    case (nil, let playlist?):
      guard action == .play else { throw Failure("bad_args: playlist is only for play") }
      guard named != .spotify else {
        throw Failure("bad_args: Spotify can't play by name; use its link as uri, or press play in Spotify once")
      }
      guard !playlist.isEmpty else { throw Failure("bad_args: playlist is empty") }
      return MediaRequest(.play, in: .music, start: String(playlist.prefix(ToolSchemas.playlistLimit)))
    case (nil, nil):
      if let named { return MediaRequest(action, in: named) }
      let open = MediaApp.allCases.filter(running)
      guard let app = open.first else {
        throw Failure("not_found: neither Spotify nor Music is open; say which app, or open one")
      }
      // Both open: whichever is playing, else Spotify.
      return MediaRequest(action, in: app, orPlaying: open.dropFirst().first)
    }
  }

  private func scroll(_ args: ToolArgs, _ hands: Hands) async throws -> Step {
    guard let direction = try args.choice("direction", from: ["up", "down", "left", "right"]) else {
      throw Failure("bad_args: direction is required")
    }
    let amount = try args.int("amount", in: 1...20, default: 3)
    let target: Target
    if args.has("id") || args.has("x") || args.has("y") {
      target = try await pointer(args, hands)
    } else {
      // Nothing named: the middle of the window last looked at.
      guard let window = state.withLock({ $0.latest?.nodes.first?.frame }) else {
        throw Failure("bad_args: give id, or x and y")
      }
      let at = CGPoint(x: window.midX, y: window.midY)
      let found = await hands.facts(at: at)
      target = Target(at: at, facts: found.facts, app: found.app, id: nil, frame: nil, display: try display(0))
    }
    let (dx, dy) =
      switch direction {
      case "up": (0, -amount)
      case "down": (0, amount)
      case "left": (-amount, 0)
      default: (amount, 0)
      }
    let at = target.at
    return Step(
      tool: "scroll", action: direction, kind: .scroll, facts: target.facts, app: target.app, id: target.id,
      because: .user, hashParts: ["scroll", direction, String(amount)], aim: at
    ) { () throws(HandsError) in try await hands.scroll(at: at, dx: dx, dy: dy) }
  }

  /// Where a click or scroll goes: an element's middle, or a model-space point.
  struct Target {
    var at: CGPoint
    var facts: TargetFacts
    var app: AppInfo?
    var id: ElementID?
    var frame: CGRect?
    var display: DisplayInfo
  }

  private func pointer(_ args: ToolArgs, _ hands: Hands) async throws -> Target {
    if let id = try args.id() {
      let (facts, app, frame) = try await hands.facts(of: id)
      guard let frame else { throw Failure("not_found: \(id) has no position on screen") }
      let at = CGPoint(x: frame.midX, y: frame.midY)
      try checkFence(rect: frame, "\(id)")
      // The click lands on whatever window is on top there, which the rules haven't seen.
      if let owner = WindowOwner.at(at), owner.pid != app.pid {
        throw Failure(
          "covered: a window of \(owner.name) is over \(id); use ui_act on it, or bring its window to the front first")
      }
      let display = try Geometry.display(containing: at, in: Displays.current()) ?? display(0)
      return Target(at: at, facts: facts, app: app, id: id, frame: frame, display: display)
    }
    guard let point = try args.point() else { throw Failure("bad_args: give id, or x and y") }
    let display = try display(try args.display())
    let at = Geometry.toQuartz(point, on: display)
    guard display.frame.contains(at) else { throw Failure("bad_args: that point is off display \(display.number)") }
    // A coordinate click is checked against whatever is under it (research §7.2).
    let found = await hands.facts(at: at)
    return Target(at: at, facts: found.facts, app: found.app, id: nil, frame: nil, display: display)
  }
}
