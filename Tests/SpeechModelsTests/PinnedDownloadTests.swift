import CryptoKit
import Foundation
import Synchronization
import Testing

@testable import SpeechModels

/// A server made of a dictionary, by the last part of the address.
final class FakeServer: URLProtocol {
  struct Answer: Sendable {
    var body: Data
    /// The line drops after this many bytes.
    var dropsAfter: Int?
    var takesRanges = true
    var status: Int?
  }
  static let answers = Mutex<[String: Answer]>([:])
  static let ranges = Mutex<[String: [String?]]>([:])

  static var configuration: URLSessionConfiguration {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [FakeServer.self]
    return configuration
  }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}

  override func startLoading() {
    guard let url = request.url, let answer = Self.answers.withLock({ $0[url.lastPathComponent] }) else { return }
    let range = request.value(forHTTPHeaderField: "Range")
    Self.ranges.withLock { $0[url.lastPathComponent, default: []].append(range) }
    let from =
      answer.takesRanges ? range.flatMap { Int($0.dropFirst("bytes=".count).dropLast()) } ?? 0 : 0
    let status = answer.status ?? (from > 0 ? 206 : 200)
    let headers = from > 0 ? ["Content-Range": "bytes \(from)-\(answer.body.count - 1)/\(answer.body.count)"] : [:]
    guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers) else {
      return
    }
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    let rest = answer.body.dropFirst(from)
    if let drops = answer.dropsAfter {
      client?.urlProtocol(self, didLoad: Data(rest.prefix(drops)))
      // Long enough for what came to be handed over first.
      Thread.sleep(forTimeInterval: 0.1)
      client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
    } else {
      client?.urlProtocol(self, didLoad: Data(rest))
      client?.urlProtocolDidFinishLoading(self)
    }
  }
}

/// Plan 78: downloads that carry on, and are checked.
@Suite struct PinnedDownloadTests {
  let body = Data((0..<50_000).map { UInt8(truncatingIfNeeded: $0 * 7) })
  let name = UUID().uuidString
  let part: URL

  init() { part = FileManager.default.temporaryDirectory.appending(path: "sosia-part-\(name)/file.part") }

  private var file: PinnedFile {
    get throws {
      PinnedFile(
        url: try #require(URL(string: "https://example.com/\(name)")), bytes: body.count,
        sha256: ModelStoreTests.hash(body))
    }
  }

  private func serve(_ answer: FakeServer.Answer) { FakeServer.answers.withLock { $0[name] = answer } }

  private func fetch(_ file: PinnedFile, progress: @escaping @Sendable (Int) -> Void = { _ in }) async throws {
    try await PinnedDownload.fetch(file, into: part, configuration: FakeServer.configuration, progress: progress)
  }

  @Test func aWholeFileComesAndIsChecked() async throws {
    serve(.init(body: body))
    let last = Mutex(0)
    try await fetch(try file) { now in last.withLock { $0 = now } }
    #expect(try Data(contentsOf: part) == body)
    #expect(last.withLock { $0 } == body.count)
  }

  @Test func aDroppedOneCarriesOnFromWhereItWas() async throws {
    serve(.init(body: body, dropsAfter: 20_000))
    await #expect(throws: DownloadProblem.interrupted) { try await fetch(try file) }
    #expect(PinnedDownload.size(of: part) == 20_000)
    serve(.init(body: body))
    try await fetch(try file)
    #expect(try Data(contentsOf: part) == body)
    #expect(FakeServer.ranges.withLock { $0[name] } == [nil, "bytes=20000-"])
  }

  /// A server that answers a range with the whole file: it starts again, and doesn't add the start to the end.
  @Test func aServerWithoutRangesStartsAgain() async throws {
    try FileManager.default.createDirectory(at: part.deletingLastPathComponent(), withIntermediateDirectories: true)
    try body.prefix(9_000).write(to: part)
    serve(.init(body: body, takesRanges: false))
    try await fetch(try file)
    #expect(try Data(contentsOf: part) == body)
  }

  @Test func anotherFileIsThrownAway() async throws {
    serve(.init(body: Data(repeating: 1, count: body.count)))
    await #expect(throws: DownloadProblem.wrongFile) { try await fetch(try file) }
    #expect(!FileManager.default.fileExists(atPath: part.path))
    serve(.init(body: body + body))
    await #expect(throws: DownloadProblem.wrongFile) { try await fetch(try file) }
  }

  @Test func aRefusalSaysSo() async throws {
    serve(.init(body: Data("no".utf8), status: 404))
    await #expect(throws: DownloadProblem.refused(404)) { try await fetch(try file) }
    #expect(PinnedDownload.size(of: part) == 0)
  }

  @Test func onlyHTTPS() async throws {
    let plain = PinnedFile(url: try #require(URL(string: "http://example.com/x")), bytes: 1, sha256: "")
    await #expect(throws: DownloadProblem.refused(0)) { try await fetch(plain) }
  }

  @Test func everyModelToDownloadHasAnHTTPSAddress() throws {
    for entry in try ModelStore.standard().entries() { #expect(entry.url?.scheme == "https", "\(entry.path)") }
  }

  /// The real thing, stopped part way: `SOSIA_DOWNLOAD_TESTS=1`. 18 MB.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_DOWNLOAD_TESTS"] == "1"))
  func aRealModelStopsAndCarriesOn() async throws {
    let entry = try #require(try ModelStore.standard().entries().first { $0.path.contains("decoder") })
    let file = PinnedFile(url: try #require(entry.url), bytes: entry.bytes, sha256: entry.sha256)
    let part = part
    let first = Task { try await PinnedDownload.fetch(file, into: part) }
    while PinnedDownload.size(of: part) < 3_000_000 { try await Task.sleep(for: .milliseconds(5)) }
    first.cancel()
    _ = await first.result
    let had = PinnedDownload.size(of: part)
    #expect(had < file.bytes)
    let lowest = Mutex(Int.max)
    try await PinnedDownload.fetch(file, into: part) { now in lowest.withLock { $0 = min($0, now) } }
    #expect(lowest.withLock { $0 } > had)
    try FileManager.default.removeItem(at: part.deletingLastPathComponent())
  }
}
