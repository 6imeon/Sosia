import AppKit
import Brain
import Foundation
import Synchronization
import Testing
import WidgetFacts

@testable import SosiaApp

/// The coding agents side by side (plans 88 and 91).
@Suite struct CodeAgentTests {
  @Test func theOneNamedOrTheFirstThatCan() async {
    let ready = { (wanted: CodeAgent?, troubled: Set<CodeAgent>) in
      await CodeAgent.ready(wanted) { troubled.contains($0) ? JobTrouble("\($0.name) can't") : nil }
    }
    #expect(await ready(nil, []) == (.claudeCode, nil))
    #expect(await ready(nil, [.claudeCode]) == (.codex, nil))
    #expect(await ready(nil, [.claudeCode, .codex]) == (.grok, nil))
    #expect(await ready(nil, [.claudeCode, .codex, .grok]) == (.openCode, nil))
    #expect(await ready(nil, Set(CodeAgent.allCases)) == (.claudeCode, JobTrouble("Claude Code can't")))
    // One that is on this Mac is nearer than one to install.
    let onlyCodex = await CodeAgent.ready(nil) { JobTrouble("x", need: $0 == .codex ? .signIn : .install) }
    #expect(onlyCodex.agent == .codex && onlyCodex.trouble?.need == .signIn)
    // Never another than the one the owner named.
    #expect(await ready(.codex, [.codex]) == (.codex, JobTrouble("Codex can't")))
  }

  @Test func aRecordFromBeforeThereWereTwoIsClaudes() throws {
    let old = #"[{"name":"Tide","folder":"file:///w/Tide","session":"01A2B2BB-B4A2-7960-B309-A41872813B5C"}]"#
    let record = try #require(try JSONDecoder().decode([HandedRecord].self, from: Data(old.utf8)).first)
    #expect(record.work.agent == .claudeCode && record.work.hasBegun && !record.work.knowsSteps)
    let work = HandedWork(agent: .codex, folder: URL(filePath: "/w/Tide"), session: ConversationNumber())
    let kept = try JSONDecoder().decode(HandedRecord.self, from: JSONEncoder().encode(HandedRecord(name: "T", work)))
    #expect(kept.work.agent == .codex && kept.session == work.session)
  }

  @Test func onlyAConversationsNumberBecomesALink() {
    #expect(
      CodeAgent.codexLink("01A2B2BB-B4A2-7960-B309-A41872813B5C")?.absoluteString
        == "codex://threads/01a2b2bb-b4a2-7960-b309-a41872813b5c")
    #expect(CodeAgent.codexLink("../settings") == nil)
  }

  private static func conversation(_ name: String?, ago: TimeInterval, isOpen: Bool?, now: Date) -> CodexConversation {
    CodexConversation(
      id: name ?? "none", name: name, folder: "/w/Pebble", used: now.addingTimeInterval(-ago), isOpen: isOpen)
  }

  @Test func codexsConversationsSayOnlyWhatIsKnown() {
    let now = Date.now
    let given = [
      Self.conversation("Done", ago: 60, isOpen: false, now: now),
      Self.conversation(nil, ago: 120, isOpen: true, now: now),
      Self.conversation("Cut short", ago: 3_000, isOpen: true, now: now),
      Self.conversation("Unread", ago: 60, isOpen: nil, now: now),
    ]
    let all = AgentSession.list(given, now: now, app: "the ChatGPT app")
    #expect(all.map(\.name) == ["Pebble", "Cut short", "Unread", "Done"])
    #expect(all.map(\.state) == [.unfinished, .other, .other, .idle])
    #expect(all.map(\.cardLine) == ["Working, or asks you", "Open", "Open", "Idle"])
    #expect(all[0].line(now: now).contains("it can't be told which; last used 2 min ago"))
    #expect(all.allSatisfy { !$0.asks && $0.opens == "the ChatGPT app" })
    // Without the app only Terminal can, and never a second time for one still going there.
    let bare = AgentSession.list(given, now: now, app: nil)
    #expect(bare.map(\.opens) == [nil, "Terminal", "Terminal", "Terminal"])
  }

  /// Whether an open one of Grok Build's is at work can't be told, so it isn't said (plan 91).
  @Test func groksConversationsSayOnlyWhatIsKnown() {
    let now = Date.now
    let all = AgentSession.list(
      [
        SavedConversation(id: "a", name: "Done", folder: "/w/Tide", used: now),
        SavedConversation(id: "b", name: "", folder: "/w/Pebble", used: now, pid: 42),
      ], of: .grok, app: { $0 == 42 ? "Terminal" : nil })
    #expect(all.map(\.name) == ["Pebble", "Done"] && all.map(\.state) == [.other, .saved])
    #expect(all.map(\.cardLine) == ["Open in Terminal", "Saved"] && all.map(\.opens) == ["Terminal", "Terminal"])
    #expect(all.allSatisfy { $0.agent == .grok && !$0.asks })
  }

  /// OpenCode doesn't say which are open, and its numbers aren't UUIDs (plan 94).
  @Test func openCodesConversationsAreSavedOnes() throws {
    let all = AgentSession.list(
      [SavedConversation(id: "ses_d4c6", name: "Tide app", folder: "/w/Tide", used: .now)], of: .openCode)
    #expect(all.map(\.agent) == [.openCode] && all.map(\.state) == [.saved] && all.map(\.opens) == ["Terminal"])
    let number = try #require(ConversationNumber("ses_d4c6"))
    #expect(number.isWritten("ses_d4c6") && !number.isWritten("SES_D4C6"))
    // It is a word of a command in Terminal.
    for bad in ["", "-c", "a b", "$(x)", "ses;x", String(repeating: "a", count: 101)] {
      #expect(ConversationNumber(bad) == nil)
    }
    let kept = try JSONEncoder().encode([number])
    #expect(String(decoding: kept, as: UTF8.self) == #"["ses_d4c6"]"#)
    #expect(try JSONDecoder().decode([ConversationNumber].self, from: kept) == [number])
  }

  @Test func theToolTellsOfBothAndOneThatFailsHidesNothing() async {
    let now = Date.now
    let codex = AgentSession.list([Self.conversation("Tide", ago: 60, isOpen: true, now: now)], now: now, app: nil)
    let rig = HostRig(
      answer: .cancelled,
      desks: [.claudeCode: AgentDesk { .unreadable(version: "9.0.0") }, .codex: AgentDesk { .sessions(codex) }])
    let said = await rig.call("agents", [:])
    #expect(!said.isError)
    #expect(said.firstText?.contains("can't read this version of Claude Code (9.0.0)") == true)
    #expect(said.firstText?.contains("Codex, 1 used in the last hour:") == true)
    let merged = AgentDesk.all([.claudeCode: AgentDesk { .notInstalled }, .codex: AgentDesk { .sessions(codex) }])
    #expect(await merged.sessions() == .sessions(codex))
  }

  /// How much of its square each logo fills, drawn as the card draws it. macOS once left a piece of one out (plan 88).
  @Test(arguments: [(CodeAgent.claudeCode, 0.398), (.codex, 0.725), (.grok, 0.225), (.openCode, 0.72), (.hermes, 0.53)])
  func theLogoIsDrawnWhole(_ agent: CodeAgent, _ share: Double) throws {
    let side = 96
    let image = try #require(NSImage(data: agent.mark.logo))
    let bitmap = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
    NSGraphicsContext.restoreGraphicsState()
    if let folder = ProcessInfo.processInfo.environment["SOSIA_LOGO_PICTURES"] {
      for (name, logo) in [("day", agent.mark.logo), ("night", agent.mark.nightLogo)] {
        try logo?.write(to: URL(filePath: folder).appending(path: "\(agent.rawValue)-\(name).svg"))
      }
    }
    let filled = (0..<side * side).count { (bitmap.colorAt(x: $0 % side, y: $0 / side)?.alphaComponent ?? 0) > 0.5 }
    let part = Double(filled) / Double(side * side)
    #expect(abs(part - share) < 0.01, "\(part)")
  }
}
