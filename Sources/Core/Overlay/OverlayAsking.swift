import AppKit

/// The confirm row, and the box to type in.
extension Overlay {
  // MARK: - Confirm

  /// Shows the question in the island's ask row and in a tag beside the target, rings the target, dims the edge
  /// light, and takes Return or Esc (§6.5). `answer` is called once, with true only for the user's own Return or
  /// click. Asleep, it answers no at once.
  public func showConfirm(_ card: ConfirmCard, answer: @escaping (Bool) -> Void) {
    // While the owner types to Sosia, a question doesn't take the keyboard: the Return that sends their words must never
    // answer it. A click can, and it takes the keyboard once Return or Esc closes the field (SPEC §11).
    presentConfirm(card, takesKeys: typePanel == nil, answer: answer)
  }

  /// After Stop: whether the jobs still at work are to end too (plan 104). A question of a step's own takes its place, and
  /// so does waking; then nobody answered, and they work on. Unanswered for `wait` it is a no: it has the keyboard, and a
  /// Return much later would be meant for something else.
  public func askToStop(
    _ card: ConfirmCard, wait: Duration = .seconds(60), answer: @escaping (Bool) -> Void
  ) {
    presentConfirm(card, takesKeys: true, answer: answer)
    guard let panel = confirmPanel else { return }
    asksToStop = true
    Task { [weak self, weak panel] in
      try? await Task.sleep(for: wait)
      if let panel, self?.confirmPanel === panel { panel.dismiss() }
    }
  }

  /// Esc, where the panel itself can't hear it: without Accessibility a hot key takes it.
  public func leaveJobsAtWork() { if asksToStop { confirmPanel?.dismiss() } }

  // MARK: - Typing (plan 69)

  /// Opens the field with the beginning of a message in it, for the owner to finish (plan 96).
  /// False when it can't open, as while a question waits for Return.
  public func startTyping(_ beginning: String) -> Bool {
    if typePanel != nil { return true }
    // What they left there unsent stays theirs.
    let isOurs = typeDraft.text.isEmpty
    if isOurs { typeDraft = TypePanel.Draft(text: beginning) }
    typeBeginning = isOurs ? beginning : nil
    toggleTyping()
    if typePanel == nil, isOurs { typeDraft = TypePanel.Draft() }
    return typePanel != nil
  }

  /// Opens the field under the island, or closes it. Not while a question waits for Return.
  public func toggleTyping() {
    if let panel = typePanel {
      panel.end()
      return
    }
    guard isAwake, confirmPanel == nil, let screen = activeScreen ?? NSScreen.screens.first else { return }
    var top = underIsland(on: screen)
    let half = TypePanel.width / 2 + 8
    top.x = min(max(top.x, screen.visibleFrame.minX + half), screen.visibleFrame.maxX - half)
    let panel = TypePanel(top: top, visible: screen.visibleFrame, draft: typeDraft, theme: model.theme)
    panel.onSend = { [weak self] text, pasted in
      self?.typeDraft = TypePanel.Draft()
      self?.closeTyping(byKey: true)
      self?.onTyped?(text, pasted)
    }
    panel.onClose = { [weak self] draft, byKey in
      // A beginning they added nothing to isn't theirs to keep.
      self?.typeDraft = draft.text == self?.typeBeginning ? TypePanel.Draft() : draft
      self?.typeBeginning = nil
      self?.closeTyping(byKey: byKey)
      self?.onTyping?(false)
    }
    typePanel = panel
    typingTouch.set(true)
    onTyping?(true)
    panel.orderFrontRegardless()
    panel.makeKey()
  }

  /// Ten points under the island, and under the transcript when that is there: the middle of the top of what goes there.
  func underIsland(on screen: NSScreen) -> CGPoint {
    layoutIsland()
    let island = island?.frame ?? CGRect(x: screen.frame.midX, y: screen.visibleFrame.maxY, width: 0, height: 0)
    var top = CGPoint(x: island.midX, y: island.minY + IslandView.margin.bottom - 10)
    if transcriptShown, let transcript = transcriptPanel?.frame {
      top.y = min(top.y, transcript.minY + TranscriptView.margin.bottom - 10)
    }
    return top
  }

  /// Closed with a key, the keyboard goes to a question that came meanwhile, which then waits afresh. A click elsewhere is
  /// a no to it, as it is without the field: the owner has moved on.
  private func closeTyping(byKey: Bool) {
    guard let panel = typePanel else { return }
    typePanel = nil
    typingTouch.set(false)
    panel.orderOut(nil)
    if byKey { confirmPanel?.takeKeys() } else { confirmPanel?.dismiss() }
  }

  func presentConfirm(_ card: ConfirmCard, takesKeys: Bool, answer: @escaping (Bool) -> Void) {
    hideConfirm()
    guard isAwake else {
      answer(false)
      return
    }
    let target = card.frame.map { MarkGeometry.cocoa($0, primaryHeight: primaryHeight) }
    let screens = NSScreen.screens
    let screen =
      target.flatMap { rect in screens.first { $0.frame.intersects(rect) } } ?? activeScreen ?? screens.first
    guard let screen else {
      answer(false)
      return
    }
    // One that can't be read whole can't be approved.
    guard ConfirmPanel.size(for: card).height <= screen.visibleFrame.height - 16 else {
      answer(false)
      return
    }
    model.ask = card
    layoutIsland()
    let islandFrame = island?.frame ?? CGRect(x: screen.frame.midX, y: screen.visibleFrame.maxY, width: 0, height: 0)
    // With no target, the card goes under the island, or under the transcript box when it shows.
    var fallback = CGPoint(x: islandFrame.midX, y: islandFrame.minY + IslandView.margin.bottom)
    if transcriptShown, let transcript = transcriptPanel?.frame {
      fallback.y = min(fallback.y, transcript.minY + TranscriptView.margin.bottom)
    }
    // Never over the field the owner is typing in, however tall it grows.
    if let field = typePanel?.frame { fallback.y = min(fallback.y, field.maxY - TypePanel.tallest) }
    let panel = ConfirmPanel(card: card, theme: model.theme, takesKeys: takesKeys)
    panel.setFrame(
      ConfirmPanel.frame(
        near: target, size: ConfirmPanel.size(for: card), screen: screen.frame, visible: screen.visibleFrame,
        fallback: fallback),
      display: false)
    panel.onAnswer = { [weak self] yes in
      self?.hideConfirm()
      // They answered with a click while typing to Sosia: the step waits for the field, so it goes, its words kept.
      if yes { self?.typePanel?.end() }
      answer(yes)
    }
    confirmPanel = panel
    confirmTarget = target
    drawRing()
    edge.fade(to: Tokens.Edge.confirmOpacity, now: CACurrentMediaTime())
    panel.alphaValue = 1
    panel.orderFrontRegardless()
    if takesKeys { panel.makeKey() }
    announce("Waiting for you. \(card.spoken)")
  }

  /// Takes the question away and gives the keyboard back.
  public func hideConfirm() {
    asksToStop = false
    guard let panel = confirmPanel else { return }
    confirmPanel = nil
    confirmTarget = nil
    panel.onAnswer = nil
    panel.orderOut(nil)
    model.ask = nil
    drawRing()
    if isAwake { edge.fade(to: model.dozing ? 0 : 1, now: CACurrentMediaTime()) }
    layoutIsland()
  }

  func drawRing() {
    for stage in stages {
      let local = confirmTarget.flatMap { target in
        target.intersects(stage.frame) ? target.offsetBy(dx: -stage.frame.minX, dy: -stage.frame.minY) : nil
      }
      stage.view.ring.show(around: local)
    }
  }
}
