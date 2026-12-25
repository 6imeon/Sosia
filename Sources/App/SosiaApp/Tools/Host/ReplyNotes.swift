import AXKit
import Brain
import CoreGraphics
import Eyes
import Overlay

/// Notes written in the reply itself (plan 54), and where there is room for them (plan 56).
nonisolated extension SosiaToolHost {
  // MARK: - A note in the reply (plan 54)

  /// The model is writing a note in its reply: finds its place, shows its words as they come, and finishes it. The
  /// calls come one after another, except `cut`, which may come while a place is being found. Returns whether the
  /// note is on its way or on screen.
  ///
  /// Only Stop keeps one away. The owner taking the mouse pauses what Sosia does, not what it says, and a note is an
  /// answer: dropped, the owner would get none.
  func replyNote(_ piece: TagPiece) async -> Bool {
    switch piece {
    case .open(let attributes):
      return await openReplyNote(attributes)
    case .words(let words):
      guard parts.stop.halted != .stopped else { return false }
      let note = state.withLock { state -> ReplyNote? in
        let text = (state.replyNote?.text ?? "") + words
        state.replyNote?.text = String(text.prefix(NoteRequest.limit))
        return state.replyNote
      }
      guard let note else { return false }
      if !note.text.isEmpty { parts.turnSeen() }
      await parts.screen.writeNote(note.tag.id, note.text)
      return true
    case .close:
      guard let note = takeReplyNote() else { return false }
      guard parts.stop.halted != .stopped, await parts.screen.endNote(note.tag.id, note.text) else {
        await parts.screen.cutNote(note.tag.id)
        return false
      }
      let said = Self.made(note.tag, "the note in your reply") + note.trouble.map { "; " + $0 }.joined()
      state.withLock { $0.replyNoteResults.append(said) }
      return true
    case .cut:
      state.withLock { $0.replyNoteCount += 1 }
      if let note = takeReplyNote() { await parts.screen.cutNote(note.tag.id) }
      return false
    }
  }

  private func takeReplyNote() -> ReplyNote? {
    state.withLock { state in
      defer { state.replyNote = nil }
      return state.replyNote
    }
  }

  private func openReplyNote(_ attributes: [String: String]) async -> Bool {
    guard parts.stop.halted != .stopped else { return false }
    let mine = state.withLock { state in
      state.replyNoteCount += 1
      return state.replyNoteCount
    }
    // What the tag says is read as the tool's arguments are. A mistake in it never costs the note: it goes in empty
    // space, and the model hears what was wrong.
    var trouble = ToolArgs.trouble(inReplyNote: attributes)
    var args = ToolArgs(replyNote: attributes)
    var place: (anchor: CGRect?, display: DisplayInfo)?
    do {
      place = try await notePlace(args)
    } catch {
      trouble.append("it went in empty space: " + Failure.words(error))
      args = ToolArgs(replyNote: attributes.filter { $0.key == "name" || $0.key == "size" || $0.key == "sticky" })
      place = try? await notePlace(args)
    }
    guard let place else { return false }
    let tag = (try? newTag(args)) ?? nextTag(nil)
    let busy = await busyMap(place.display)
    let request = NoteRequest(
      "", anchor: place.anchor, display: place.display.frame, busy: busy,
      sticky: (try? args.bool("sticky")).flatMap { $0 } ?? true, tag: tag,
      size: (try? args.textSize())?.word ?? .medium, line: true)
    // Its reply may have been cut, or Sosia stopped, while its place was found.
    let live = state.withLock { state in
      guard state.replyNoteCount == mine else { return false }
      state.replyNote = ReplyNote(tag: tag, trouble: trouble)
      return true
    }
    guard live, parts.stop.halted != .stopped else { return false }
    let started = await parts.screen.startNote(request)
    if !started { state.withLock { $0.replyNote = nil } }
    return started
  }

  /// The model hears of a note it wrote in its reply, and its id, with the next result. After the turn, the turn's
  /// own line lists it.
  func withReplyNotes(_ result: ToolResult) -> ToolResult {
    let words = state.withLock { state in
      defer { state.replyNoteResults = [] }
      return state.replyNoteResults
    }
    guard !words.isEmpty else { return result }
    var result = result
    result.content += words.map { .text($0) }
    return result
  }

  /// A note's colours and font, when the owner asked for them (plan 27).
  struct AskedLook {
    var fill: Ink?
    var ink: Ink?
    var style = MarkTextStyle()
  }

  /// Puts a note on screen, near `anchor` if there is one, and says where it went.
  func placeNote(
    _ text: String, anchor: CGRect?, display: DisplayInfo, sticky: Bool, size: Writing.Size, line: Bool,
    tag: MarkTag, look: AskedLook = AskedLook()
  ) async throws -> ToolResult {
    let busy = await busyMap(display)
    let request = NoteRequest(
      text, anchor: anchor, display: display.frame, busy: busy, sticky: sticky, tag: tag, size: size, line: line,
      fill: look.fill, ink: look.ink, style: look.style)
    guard let placed = await parts.screen.note(request) else {
      return .notDone("not_shown: the overlay isn't showing")
    }
    let place =
      switch (anchor != nil, placed.besideAnchor, request.line) {
      case (false, _, _): "a note in empty space"
      case (true, true, true): "a callout with a line to what it is about"
      case (true, true, false): "a note beside what it is about"
      case (true, false, true):
        "a callout in empty space with a long line to what it is about; there was no room near it"
      case (true, false, false): "a note in empty space; there was no room beside it"
      }
    let at = NotesShown.place(placed.frame, on: parts.displays()).map { " " + $0 } ?? ""
    var also = placed.notes
    if let missing = ToolArgs.missingTraits(look.style) { also.append(missing) }
    let extra = also.map { "; " + $0 }.joined()
    return .text(Self.made(tag, "\(place)\(at), " + (sticky ? "until removed" : "for a while") + extra))
  }

  /// Where `display` is busy: from the map made as the turn began if the screen hasn't been touched since, else from
  /// a new one.
  private func busyMap(_ display: DisplayInfo) async -> BusyMap? {
    let early = state.withLock { state -> Task<BusyMap?, Never>? in
      guard let early = state.earlyMap, early.display == display.id, early.made + Self.earlyMapLife > .now else {
        return nil
      }
      return early.map
    }
    if let map = await early?.value { return map }
    return await (parts.busyMap ?? screenBusyMap)(display)
  }

  /// Where the screen with this frame (Quartz) is busy, for a reply's note (plan 56).
  func busyMap(of frame: CGRect) async -> BusyMap? {
    let displays = parts.displays()
    // A screen the owner has kept Sosia off isn't looked at, even for this (plan 28).
    guard let display = displays.first(where: { $0.frame == frame }),
      parts.fence.current?.id ?? display.id == display.id
    else { return nil }
    return await busyMap(display)
  }

  /// Makes the busy map while the model thinks, so a note's first word doesn't wait for it (plan 54).
  func readyBusyMap() {
    guard task == nil, let display = try? display(0) else { return }
    let make = parts.busyMap ?? screenBusyMap
    let map = Task { await make(display) }
    state.withLock { $0.earlyMap = (display.id, .now, map) }
  }

  func screenChanged() {
    state.withLock { state in
      state.earlyMap = nil
      state.screenChanges += 1
    }
  }

  /// Nothing has changed the screen since the last busy map was made, so room found from it still holds (plan 56).
  func screenHolds() -> Bool {
    state.withLock { $0.earlyMap.map { $0.made + Self.earlyMapLife > .now } ?? false }
  }

  /// How long after a step the next one usually comes when the model sent several together.
  private static let stepGap: Duration = .milliseconds(300)

  /// A step is over: once no other follows, the map is made again while the model thinks, so a reply after a step
  /// opens as fast as one before any (plan 56). Only with replies on screen.
  func readyReplySoon() {
    guard task == nil, parts.replies.current == .onScreen, parts.stop.halted == nil else { return }
    screenChanged()
    let mine = state.withLock { $0.screenChanges }
    Task {
      try? await Task.sleep(for: Self.stepGap)
      // After Stop Sosia doesn't look at the screen.
      guard parts.stop.halted == nil, state.withLock({ $0.screenChanges == mine && $0.earlyMap == nil }) else { return }
      readyBusyMap()
      await parts.screen.readyReply()
    }
  }

  /// The busy map from the latest screenshot of `display`, when Sosia may see the screen.
  func screenBusyMap(_ display: DisplayInfo) async -> BusyMap? {
    guard ScreenCapture.allowed, let frame = try? await parts.capture.frame(of: display) else { return nil }
    return BusyMap.make(jpeg: frame.jpeg, frame: display.frame)
  }
}
