import Foundation
import SpeechModels
import Synchronization
import Testing

@testable import SosiaApp

/// What the setup is given in place of a network and a disk.
private nonisolated final class FakeFiles: Sendable {
  let missing: Mutex<[String]>
  let tries = Mutex<[String]>([])
  /// How each try of a file ends, first one first; then they all work.
  let ends = Mutex<[any Error]>([])

  init(_ names: [String] = ["ears", "voice"]) { missing = Mutex(names) }

  func pieces() -> [SpeechSetup.Piece] {
    missing.withLock { $0 }.compactMap { name in
      guard let url = URL(string: "https://example.com/\(name)") else { return nil }
      let file = PinnedFile(url: url, bytes: 100, sha256: "\(name)-\(UUID().uuidString)")
      return SpeechSetup.Piece(file: file, isVoice: name == "voice") { _ in
        self.missing.withLock { $0.removeAll { $0 == name } }
      }
    }
  }

  func fetch(_ file: PinnedFile, _ progress: (Int) -> Void) throws {
    tries.withLock { $0.append(file.url.lastPathComponent) }
    progress(50)
    if let end = ends.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) { throw end }
    progress(file.bytes)
  }
}

@Suite struct SpeechSetupTests {
  private func setup(_ files: FakeFiles, room: Int? = nil, retryAfter: Duration = .milliseconds(1)) -> SpeechSetup {
    SpeechSetup(
      missing: { files.pieces() }, fetch: { file, _, progress in try files.fetch(file, progress) },
      parts: FileManager.default.temporaryDirectory.appending(path: "sosia-parts-\(UUID().uuidString)"),
      room: { room }, retryAfter: retryAfter)
  }

  private func until(_ what: Comment, _ met: () -> Bool) async {
    for _ in 0..<2000 where !met() { try? await Task.sleep(for: .milliseconds(1)) }
    #expect(met(), what)
  }

  @Test func nothingIsDownloadedUntilItIsAskedFor() async {
    let files = FakeFiles()
    let setup = setup(files)
    await setup.look()
    #expect(setup.stage == .needed)
    #expect(setup.total == 200)
    #expect(files.tries.withLock { $0 }.isEmpty)
  }

  /// Sosia hears as soon as it can, while the voice still comes.
  @Test func hearingComesFirstThenTheVoice() async {
    let files = FakeFiles()
    let setup = setup(files)
    var said: [String] = []
    setup.onFetching = { said.append($0 ? "began" : "over") }
    setup.onHearing = { said.append("hears") }
    setup.onVoice = { said.append("voice") }
    setup.start()
    await until("it is ready") { setup.stage == .ready }
    await until("and over") { said.last == "over" }
    #expect(said == ["began", "hears", "voice", "over"])
    #expect(setup.done == setup.total)
  }

  @Test func aDroppedLineIsTriedAgain() async {
    let files = FakeFiles()
    files.ends.withLock { $0 = [DownloadProblem.interrupted, DownloadProblem.interrupted] }
    let setup = setup(files)
    setup.start()
    await until("it is ready") { setup.stage == .ready }
    #expect(files.tries.withLock { $0 } == ["ears", "ears", "ears", "voice"])
  }

  @Test func whatGoesWrongIsSaidAndItCanBeTriedAgain() async {
    let files = FakeFiles()
    files.ends.withLock { $0 = [DownloadProblem.refused(503)] }
    let setup = setup(files)
    var fetching: [Bool] = []
    setup.onFetching = { fetching.append($0) }
    setup.start()
    await until("it says so") { setup.problem != nil && fetching.last == false }
    #expect(setup.stage == .needed)
    await until("it can be pressed again") {
      setup.start()
      return setup.stage == .ready
    }
    #expect(setup.problem == nil)
  }

  /// Stopped, the button to carry on works as soon as it shows.
  @Test func stoppedItCarriesOnAtOnce() async {
    let files = FakeFiles()
    files.ends.withLock { $0 = Array(repeating: DownloadProblem.interrupted, count: 2) }
    let setup = setup(files, retryAfter: .seconds(60))
    setup.start()
    await until("it is trying") { files.tries.withLock { $0.count } == 1 }
    setup.stop()
    await until("it stopped") { setup.stage == .needed }
    #expect(setup.problem == nil)
    files.ends.withLock { $0 = [] }
    setup.start()
    await until("it is ready") { setup.stage == .ready }
  }

  @Test func withoutRoomNothingIsDownloaded() async {
    let files = FakeFiles()
    let setup = setup(files, room: 1_000)
    setup.start()
    await until("it says so") { setup.problem != nil }
    #expect(setup.problem?.contains("free") == true)
    #expect(files.tries.withLock { $0 }.isEmpty)
  }

  @Test func withNothingMissingItIsReady() async {
    let setup = setup(FakeFiles([]))
    await setup.look()
    #expect(setup.stage == .ready)
  }

  @Test func theDiskImageAndDownloadsArentPlacesToStay() {
    #expect(HomeFolder.isLasting("/Applications/Sosia.app"))
    #expect(!HomeFolder.isLasting("/Volumes/Sosia/Sosia.app"))
    #expect(!HomeFolder.isLasting("/private/var/folders/x/T/AppTranslocation/1/d/Sosia.app"))
  }
}
