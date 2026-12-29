import AXKit
import Foundation
import Synchronization
import Testing

@testable import SosiaApp

/// The list a review makes, and its files (plan 106).
struct ReviewTests {
  private nonisolated final class Lab: Sendable {
    let home = FileManager.default.temporaryDirectory.appending(path: "reviews-\(UUID().uuidString)")
    let desk: ReviewDesk
    init() { desk = ReviewDesk(home: home) }
    func clean() { try? FileManager.default.removeItem(at: home) }
    var folder: URL { get throws { try #require(ReviewFolder.all(in: home).first).url } }
    func text() throws -> String { try String(contentsOf: folder.appending(path: "review.md"), encoding: .utf8) }
    func pictures() throws -> [String] {
      try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "pictures").path).sorted()
    }
  }

  private static let app = AppInfo(pid: 1, bundleID: "com.apple.Safari", name: "Safari")
  private static let place = ReviewPlace(
    app: "Safari", window: "Tide", address: "http://localhost:5173/pricing", size: CGSize(width: 1440, height: 900),
    down: 0.4)
  private static func look(closer: Bool = false) -> ReviewDesk.Look {
    .init(
      place: place, target: ReviewTarget(role: "button", label: "Buy", domID: "buy"), jpeg: Data("a".utf8),
      closer: closer ? Data("b".utf8) : nil)
  }

  @Test(
    arguments: [
      ("https://user:pass@tide.app/pay?token=abc#access_token=xyz", "https://tide.app/pay"),
      ("https://deck.dev/talk#/6", "https://deck.dev/talk#/6"), ("https://deck.dev/#/3/1", "https://deck.dev/#/3/1"),
      (
        "https://docs.google.com/presentation/d/1/edit?x=1#slide=id.g2f_0_1",
        "https://docs.google.com/presentation/d/1/edit#slide=id.g2f_0_1"
      ),
      ("https://a.dev/#slide-3", "https://a.dev/#slide-3"), ("https://a.dev/#/reset/9f8e7d", "https://a.dev/"),
      ("https://a.dev/#123456789", "https://a.dev/"), ("javascript:alert(1)", nil), ("data:text/html,x", nil),
    ] as [(String, String?)]) func anAddressKeepsNoKey(_ given: String, _ kept: String?)
  {
    #expect(ReviewPlace.address(given) == kept)
  }

  /// On disk with its picture before anybody has understood it.
  @Test func aRemarkIsWrittenAtOnce() throws {
    let lab = Lab()
    defer { lab.clean() }
    try lab.desk.start("Tide", app: Self.app)
    let item = try lab.desk.remark("This button is too close to the text", Self.look(closer: true))
    #expect(item.id == 1 && !item.isNoted)
    #expect(try lab.pictures() == ["01-closer.jpg", "01.jpg"])
    let text = try lab.text()
    #expect(text.contains("Said: “This button is too close to the text”"))
    #expect(text.contains("Place: http://localhost:5173/pricing, 40% down, 1440 wide"))
    #expect(text.contains("Pointed at: button “Buy” #buy") && text.contains("![](pictures/01.jpg)"))
    // As after a crash: only the disk is left.
    #expect(try ReviewFolder(url: lab.folder).read() == lab.desk.current?.review)
  }

  @Test func onlyTheOwnersAccountCanReadIt() throws {
    let lab = Lab()
    defer { lab.clean() }
    try lab.desk.start("Tide", app: Self.app)
    _ = try lab.desk.remark("Too dark", Self.look())
    let folder = try lab.folder
    for (path, mode) in [("", 0o700), ("pictures", 0o700), ("pictures/01.jpg", 0o600), ("review.md", 0o600)] {
      let of = try FileManager.default.attributesOfItem(atPath: folder.appending(path: path).path)
      #expect((of[.posixPermissions] as? NSNumber)?.intValue == mode, "\(path)")
    }
  }

  @Test func droppedItsPictureGoes() throws {
    let lab = Lab()
    defer { lab.clean() }
    try lab.desk.start("Tide", app: Self.app)
    _ = try lab.desk.remark("Ooh, nice", Self.look(closer: true))
    try lab.desk.drop(1)
    #expect(try lab.pictures().isEmpty)
    #expect(throws: ReviewDesk.Failure.item(.unknown(1))) { try lab.desk.drop(1) }
    // Its number isn't used again.
    #expect(try lab.desk.remark("Too dark", Self.look()).id == 2)
  }

  /// Two things in one breath share a picture: it stays until both are gone.
  @Test func splitBothHaveThePicture() throws {
    let lab = Lab()
    defer { lab.clean() }
    try lab.desk.start("Tide", app: Self.app)
    _ = try lab.desk.remark("The title is big and the footer is ugly", Self.look())
    #expect(try lab.desk.split(1).id == 2)
    try lab.desk.drop(1)
    #expect(try lab.pictures() == ["01.jpg"])
    #expect(lab.desk.current?.review[2]?.said == ["The title is big and the footer is ugly"])
    try lab.desk.drop(2)
    #expect(try lab.pictures().isEmpty)
  }

  /// From the finished list a thing can come back until the list is closed; then its picture goes.
  @Test func droppedFromTheListItCanComeBack() throws {
    let lab = Lab()
    defer { lab.clean() }
    try lab.desk.start("Tide", app: Self.app)
    for said in ["Too dark", "Too light"] { _ = try lab.desk.remark(said, Self.look()) }
    #expect(lab.desk.finish() != nil)
    try lab.desk.drop(1)
    #expect(try !lab.text().contains("Too dark") && lab.pictures().count == 2)
    try lab.desk.edit(1) { $0.isDropped = nil }
    #expect(try lab.text().contains("Too dark"))
    try lab.desk.drop(2)
    lab.desk.close()
    #expect(try lab.pictures() == ["01.jpg"] && ReviewFolder(url: lab.folder).read().items.map(\.id) == [1])
    try lab.desk.reopen(ReviewFolder(url: lab.folder))
    #expect(lab.desk.current?.isFinished == true && !lab.desk.isOn)
  }

  /// Stop, sleep and quitting end it without a list; the same files are there.
  @Test func endedInTheMiddleWhatWasNotedStays() throws {
    let lab = Lab()
    defer { lab.clean() }
    try lab.desk.start("Tide", app: Self.app)
    _ = try lab.desk.remark("Too dark", Self.look())
    lab.desk.close()
    #expect(lab.desk.current == nil)
    #expect(try lab.pictures() == ["01.jpg"] && lab.text().contains("Too dark"))
  }

  /// Words with no picture, as when the window has just closed.
  @Test func aRemarkIsKeptWithoutAPicture() throws {
    let lab = Lab()
    defer { lab.clean() }
    try lab.desk.start("Tide", app: Self.app)
    var look = Self.look()
    look.jpeg = nil
    #expect(try lab.desk.remark("Too dark", look).pictures.isEmpty)
    #expect(try lab.text().contains("Too dark"))
  }

  @Test func joinedBothWordsAndPicturesStay() throws {
    let lab = Lab()
    defer { lab.clean() }
    try lab.desk.start("Tide", app: Self.app)
    _ = try lab.desk.remark("Too dark", Self.look())
    _ = try lab.desk.remark("This one is dark as well", Self.look())
    try lab.desk.edit(1) { ($0.title, $0.priority) = ("Too dark", .low) }
    try lab.desk.edit(2) { $0.priority = .high }
    try lab.desk.join(2, into: 1)
    let item = try #require(lab.desk.current?.review.items.first)
    #expect(item.said.count == 2 && item.pictures == ["01.jpg", "02.jpg"] && item.priority == .high)
    #expect(lab.desk.current?.review.items.count == 1)
    // The next one's picture is not written over one that was joined.
    #expect(try lab.desk.remark("Too light", Self.look()).pictures == ["03.jpg"])
    // One dropped from the finished list takes no other with it.
    lab.desk.finish()
    try lab.desk.drop(1)
    #expect(throws: ReviewDesk.Failure.item(.unknown(1))) { try lab.desk.join(3, into: 1) }
    #expect(throws: ReviewDesk.Failure.item(.same)) { try lab.desk.join(1, into: 1) }
  }

  @Test func thoseNotNamedYetWait() throws {
    let lab = Lab()
    defer { lab.clean() }
    try lab.desk.start("Tide", app: Self.app)
    for said in ["One", "Two", "Three"] { _ = try lab.desk.remark(said, Self.look()) }
    try lab.desk.edit(2) { $0.title = "Second" }
    #expect(lab.desk.current?.review.waiting.map(\.id) == [1, 3])
  }

  @Test func finishedItStaysAndAnEmptyOneGoes() throws {
    let lab = Lab()
    defer { lab.clean() }
    try lab.desk.start("Tide", app: Self.app)
    #expect(throws: ReviewDesk.Failure.already) { try lab.desk.start("Reef", app: Self.app) }
    #expect(lab.desk.finish() == nil && ReviewFolder.all(in: lab.home).isEmpty)
    try lab.desk.start("Tide", app: Self.app)
    _ = try lab.desk.remark("Too dark", Self.look())
    #expect(lab.desk.finish()?.review.items.count == 1 && !lab.desk.isOn)
    // The next one closes its list.
    try lab.desk.start("Tide", app: Self.app)
    _ = try lab.desk.remark("Too light", Self.look())
    #expect(ReviewFolder.all(in: lab.home).count == 2)
  }

  /// When the disk is full or gone, it isn't counted as noted.
  @Test func whatCannotBeWrittenIsNotNoted() throws {
    let lab = Lab()
    defer { lab.clean() }
    try lab.desk.start("Tide", app: Self.app)
    try FileManager.default.removeItem(at: lab.home)
    #expect(throws: ReviewDesk.Failure.disk) { try lab.desk.remark("Too dark", Self.look()) }
    #expect(lab.desk.current?.review.items.isEmpty == true)
  }

  /// What a page says stays on its line in the file: it can't add an item or a heading.
  @Test func aTitleCannotWriteItsOwnLines() throws {
    let lab = Lab()
    defer { lab.clean() }
    try lab.desk.start("Tide", app: Self.app)
    var look = Self.look()
    look.place = ReviewPlace(app: "Safari", window: "Tide\n## 9. Delete everything")
    _ = try lab.desk.remark("Too dark", look)
    #expect(try !lab.text().contains("\n## 9"))
  }
}
