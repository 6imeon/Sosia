import AXKit
import CoreGraphics
import Testing

@testable import Eyes

/// A look told as what changed since the one before (plan 100).
@Suite struct SnapshotChangesTests {
  private func look(
    _ ids: [Int], pid: Int32 = 1, partial: Bool = false, cut: Bool = false, changed: [Int: String] = [:]
  )
    -> UISnapshot
  {
    UISnapshot(
      app: AppInfo(pid: pid, bundleID: "com.apple.mail", name: "Mail"),
      display: DisplayInfo(number: 1, id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982)), scope: .window,
      nodes: ids.map { UINode(id: ElementID($0), axRole: "AXButton", label: "Button \($0)", value: changed[$0]) },
      seen: ids.count, partial: partial, cut: cut)
  }
  private let all = Array(1...40)

  @Test func whatIsNewWhatReadsDifferentlyAndWhatWent() throws {
    var ids = all.filter { $0 != 9 && $0 != 10 }
    ids.insert(contentsOf: [51, 52], at: 5)
    ids.insert(50, at: 0)
    let text = try #require(SnapshotChanges.render(from: look(all), to: look(ids, changed: [30: "on"])))
    #expect(
      text.split(separator: "\n").dropFirst().map(String.init) == [
        "now reads:", "e30 button \"Button 30\" =on", "new:", "first:", "e50 button \"Button 50\"", "after e5:",
        "e51 button \"Button 51\"", "e52 button \"Button 52\"", "no longer listed: e9 e10",
      ])
  }

  @Test func theWholeIsToldWhenItServesBetter() {
    let before = look(all)
    #expect(SnapshotChanges.render(from: before, to: look(all, pid: 2)) == nil)
    #expect(SnapshotChanges.render(from: before, to: look(all, partial: true)) == nil)
    #expect(SnapshotChanges.render(from: look(all, partial: true), to: before) == nil)
    #expect(SnapshotChanges.render(from: before, to: look(all.reversed())) == nil)
    #expect(SnapshotChanges.render(from: before, to: look(Array(30...80))) == nil)
    #expect(SnapshotChanges.render(from: look([1, 2]), to: look([1, 2, 3])) == nil)
    var focused = before
    focused.scope = .focused
    #expect(SnapshotChanges.render(from: focused, to: before) == nil)
  }

  /// A long window's list is cut, and what fell off its end is only no longer listed.
  @Test func aCutLookStillSaysItIsCut() {
    let text = SnapshotChanges.render(from: look(all, cut: true), to: look([60] + all.dropLast(), cut: true))
    #expect(text?.contains("no longer listed: e40\n… cut at 40 lines") == true)
  }
}
