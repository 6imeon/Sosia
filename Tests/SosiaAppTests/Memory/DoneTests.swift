import Brain
import CoreGraphics
import Eyes
import Foundation
import Overlay
import Safety
import Synchronization
import Testing
import WidgetFacts

@testable import SosiaApp

/// Done means checked, and what Sosia did (plan 70).
@Suite struct DoneCheckTests {
  private func look(_ words: [String], cut: Bool = false) -> UISnapshot {
    StepListTests.window(
      words.enumerated().map { StepListTests.node($0.offset + 2, "AXButton", $0.element) }, cut: cut)
  }

  @Test func theLookDecidesAndWhatCantBeReadIsNotSure() {
    let window = look(["Sent", "Inbox", "Drafts", "Archive", "Junk"])
    #expect(DoneCheck(.shows, "sent").held(in: window) == .yes)
    #expect(DoneCheck(.shows, "Delivered").held(in: window) == .no)
    #expect(DoneCheck(.gone, "Delivered").held(in: window) == .yes)
    #expect(DoneCheck(.gone, "Inbox").held(in: window) == .no)
    // Not all of the window, or an app that says little: its silence proves nothing.
    for part in [look(["Sent", "Inbox", "Drafts", "Archive", "Junk"], cut: true), look(["Sent"])] {
      #expect(DoneCheck(.shows, "Sent").held(in: part) == .yes)
      #expect(DoneCheck(.shows, "Delivered").held(in: part) == .notSure)
      #expect(DoneCheck(.gone, "Delivered").held(in: part) == .notSure)
    }
    #expect(DoneCheck(.shows, "Sent").held(in: UISnapshot?.none) == .notSure)
    // A long list shows only some of its rows.
    var list = window
    list.hasUnread = true
    #expect(DoneCheck(.gone, "Receipt 5").held(in: list) == .notSure)
    #expect(DoneCheck(.gone, "Inbox").held(in: list) == .no)
  }

  /// The owner clicked into another app as the job ended.
  @Test func theAppWorkedInCountsAndSoDoesTheOneInFront() {
    let worked = look(["Draft", "Inbox", "Drafts", "Archive", "Junk"])
    let front = look(["Sent", "News", "Sport", "Weather", "Travel"])
    #expect(DoneCheck(.gone, "Draft").held(in: [worked, front]) == .no)
    #expect(DoneCheck(.gone, "Receipt").held(in: [worked, front]) == .yes)
    #expect(DoneCheck(.gone, "Receipt").held(in: [nil, front]) == .notSure)
    #expect(DoneCheck(.shows, "Sent").held(in: [worked, front]) == .yes)
    #expect(DoneCheck(.shows, "Receipt").held(in: [worked, front]) == .no)
    #expect(DoneCheck(.shows, "Sent").held(in: []) == .notSure)
  }

  @Test func aFileIsLookedForAtItsPath() throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "sosia-done-\(UUID().uuidString)")
    #expect(DoneCheck(.file, file.path).heldOnDisk() == .no)
    #expect(DoneCheck(.noFile, file.path).heldOnDisk() == .yes)
    // Nothing can be said of a folder that isn't there.
    #expect(DoneCheck(.noFile, file.path + "/in/it").heldOnDisk() == .notSure)
    try Data().write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    #expect(DoneCheck(.file, file.path).heldOnDisk() == .yes)
  }

  @Test(arguments: [
    #"{}"#, #"{"shows": " "}"#, #"{"shows": "a", "gone": "b"}"#, #"{"file": "notes.txt"}"#, #"{"gone": "★"}"#,
  ]) func aCheckSaysOneThing(json: String) throws {
    let value = try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
    #expect(throws: (any Error).self) { try DoneCheck(ToolArgs(value, known: DoneCheck.names)) }
  }

  @Test func onlyAllOfItIsDone() {
    let (yes, no, maybe) = (
      Checked(check: .init(.shows, "Sent"), held: .yes), Checked(check: .init(.gone, "Draft"), held: .no),
      Checked(check: .init(.shows, "5 items"), held: .notSure)
    )
    #expect(Checked.words([yes]) == "checked: it holds. The job is done")
    let words = Checked.words([yes, no, maybe])
    #expect(words.hasPrefix("checked: 1 of 3 hold.\nno: “Draft” is gone\nnot sure: “5 items” shows\n"))
    #expect(words.contains("not shown to be done"))
  }
}

@Suite struct JobDiaryTests {
  /// Tuesday 22 December 2026, at 14:05 here.
  private static let tuesday: Date = {
    var parts = DateComponents()
    (parts.year, parts.month, parts.day, parts.hour, parts.minute) = (2026, 12, 22, 14, 5)
    return Calendar.current.date(from: parts) ?? .distantPast
  }()
  private let file = FileManager.default.temporaryDirectory.appending(path: "sosia-diary-\(UUID().uuidString)/Did.md")
  private func diary(kept: Bool = true, day: Date = Self.tuesday) -> JobDiary {
    JobDiary(kept: kept, file: file, now: { day })
  }
  private func tidy() { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
  private let held = [Checked(check: .init(.shows, "Taxes"), held: .yes)]

  private func done(_ diary: JobDiary, _ did: String?, steps: Int = 1) {
    var job: Int?
    for n in 0..<steps { job = diary.add(.init(words: "Press “Button \(n)”", app: "Finder"), to: job) }
    if let did { diary.check(job, did: did, held) }
    diary.close(job)
    // Once only.
    diary.close(job)
  }

  @Test func eachJobGetsOneLineUnderItsDay() throws {
    defer { tidy() }
    done(diary(), "Moved five receipts into Taxes")
    done(diary(), nil, steps: 3)
    // Too small to be worth a line.
    done(diary(), nil, steps: 2)
    done(diary(day: Self.tuesday.addingTimeInterval(86_400)), "Sent the invoice")
    let text = try String(contentsOf: file, encoding: .utf8)
    #expect(
      text.hasSuffix(
        """
        ## 2026-12-22

        - 14:05 · Moved five receipts into Taxes · Finder · checked 1 of 1
        - 14:05 · 3 steps · Finder · not checked

        ## 2026-12-23

        - 14:05 · Sent the invoice · Finder · checked 1 of 1

        """))
    // Names from the screen stay out of the file.
    #expect(!text.contains("Button"))
    let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
    #expect(mode == 0o600)
  }

  @Test func offItWritesNothingButStillKnowsWhatItDid() {
    let diary = diary(kept: false)
    done(diary, "Moved five receipts into Taxes")
    #expect(!diary.isWritten)
    let told = diary.told(day: nil, words: nil)
    #expect(told.contains("Moved five receipts") && told.contains("1. Press “Button 0” in Finder"))
    #expect(diary.told(day: "2026-12-01", words: nil).contains("Settings → Memory"))
  }

  /// Turned off, what the file already holds is no longer read.
  @Test func offTheFileIsTheOwnersAlone() {
    defer { tidy() }
    done(diary(), "Moved five receipts into Taxes")
    let later = diary(kept: false, day: Self.tuesday.addingTimeInterval(86_400))
    #expect(later.isWritten)
    #expect(later.told(day: "2026-12-22", words: nil).hasPrefix("nothing found"))
  }

  @Test func quittingWritesTheLastJob() throws {
    defer { tidy() }
    let diary = diary()
    let job = diary.add(.init(words: "Press “New Folder”", app: "Finder"), to: nil)
    diary.check(job, did: "Made a folder", held)
    diary.closeAll()
    diary.closeAll()
    let text = try String(contentsOf: file, encoding: .utf8)
    #expect(text.components(separatedBy: "Made a folder").count == 2)
  }

  @Test func aSecretStaysOutOfTheFile() throws {
    defer { tidy() }
    done(diary(), "Set the password to hunter2")
    done(diary(), "Changed the password to correcthorse")
    let text = try String(contentsOf: file, encoding: .utf8)
    #expect(!text.contains("hunter2") && !text.contains("correcthorse"))
  }

  @Test func itAnswersByDayAndByWords() throws {
    defer { tidy() }
    done(diary(), "Moved five receipts into Taxes")
    // Opened again the next day, only the file knows.
    let later = diary(day: Self.tuesday.addingTimeInterval(86_400))
    #expect(try later.dayName("Tuesday") == "2026-12-22")
    #expect(try later.dayName("yesterday") == "2026-12-22")
    #expect(try later.dayName("wednesday") == later.dayName("today"))
    #expect(throws: JobDiary.BadDay.self) { try later.dayName("last week") }
    #expect(later.told(day: "2026-12-22", words: nil).contains("Moved five receipts"))
    #expect(later.told(day: nil, words: "RECEIPTS").contains("2026-12-22 14:05"))
    #expect(later.told(day: "2026-12-23", words: nil).hasPrefix("nothing found"))
    // The one still in memory isn't told twice.
    let same = diary()
    done(same, "Sent the invoice")
    #expect(same.told(day: "2026-12-22", words: "invoice").components(separatedBy: "Sent the invoice").count == 2)
  }

  @Test func aLongJobIsCountedAndADeclinedStepIsSaid() {
    let diary = diary(kept: false)
    var job: Int?
    for n in 0..<70 { job = diary.add(.init(words: "Press “\(n)”", app: "Notes"), to: job) }
    _ = diary.add(.init(words: "Press “Send”", app: "Mail", isDeclined: true), to: job)
    #expect(diary.job(job)?.doneCount == 70)
    #expect(diary.job(job)?.apps == ["Notes"])
    let other = diary.add(.init(words: "Press “Send”", app: "Mail", isDeclined: true), to: nil)
    #expect(diary.job(other)?.doneCount == 0)
    #expect(diary.job(other)?.stepLines == ["  1. Press “Send” in Mail (the user said no)"])
  }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct FinishToolTests {
  @Test func finishLooksForItselfAndClosesTheJob() async {
    let diary = JobDiary()
    let rig = HostRig(answer: .confirmed, diary: diary)
    let done = await rig.call("finish", ["did": "Made a folder", "checks": [["file": "/tmp"]]])
    #expect(done.firstText == "checked: it holds. The job is done")
    let not = await rig.call("finish", ["did": "Made a file", "checks": [["file": "/nowhere/at-all"]]])
    #expect(not.firstText?.contains("no: /nowhere/at-all is there") == true)
    #expect(await rig.call("finish", ["did": "Nothing", "checks": []]).isError)
    #expect(await rig.call("finish", ["did": " ", "checks": [["file": "/tmp"]]]).isError)
  }

  @Test func historyTellsWhatWasDone() async {
    let diary = JobDiary()
    let job = diary.add(.init(words: "Press “New Folder”", app: "Finder"), to: nil)
    diary.close(job)
    let rig = HostRig(answer: .confirmed, diary: diary)
    #expect(await rig.call("history", [:]).firstText?.contains("Press “New Folder” in Finder") == true)
    #expect(await rig.call("history", ["day": "someday"]).isError)
  }

  @Test func theReceiptIsACardInPlaceOfTheLast() {
    var (shown, closed) = ([(Int, WidgetCard)](), [Int]())
    var last = 0
    let host = WidgetHost(
      screen: WidgetHost.Screen(
        start: {
          last += 1
          return last
        },
        show: { id, card, _ in
          shown.append((id, card))
          return true
        }, close: { closed.append($0) }, open: { _ in }),
      choices: { WidgetChoices() }, save: { _ in }, isStopped: { false })
    var job = JobRecord(id: 1, began: .now, did: "Moved the receipts")
    job.steps = [.init(words: "Press “Move”", app: "Finder")]
    job.checks = [
      Checked(check: .init(.shows, "Taxes"), held: .yes), Checked(check: .init(.gone, "Receipt 5"), held: .no),
    ]
    host.receipt(job)
    host.receipt(job)
    #expect(shown.map(\.0) == [1, 2] && closed == [1])
    #expect(shown.first?.1.title == "Moved the receipts")
    #expect(shown.first?.1.source == "1 step · Finder")
    #expect(shown.first?.1.blocks == [.items(["✓ “Taxes” shows", "✗ Not so: “Receipt 5” is gone"])])
  }
}
