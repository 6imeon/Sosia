import Foundation
import Synchronization

/// A file at an address that never changes, with its size and hash (plan 78).
public struct PinnedFile: Sendable, Equatable {
  public let url: URL
  public let bytes: Int
  public let sha256: String

  public init(url: URL, bytes: Int, sha256: String) {
    (self.url, self.bytes, self.sha256) = (url, bytes, sha256)
  }
}

public enum DownloadProblem: Error, Equatable {
  /// The line dropped, or there is none. What came is kept, so another try carries on.
  case interrupted
  /// The server said no, with this status.
  case refused(Int)
  /// What came isn't the pinned file. It is thrown away.
  case wrongFile
  /// It couldn't be written.
  case notSaved
}

/// Downloads a pinned file over https into a part file, carrying on from what an earlier try left, and checks it.
public enum PinnedDownload {
  /// When it returns, `part` is the whole file and its hash is right. `progress` gets the bytes there so far, on a
  /// background queue.
  public static func fetch(
    _ file: PinnedFile, into part: URL, configuration: URLSessionConfiguration = .ephemeral,
    progress: @escaping @Sendable (Int) -> Void = { _ in }
  ) async throws {
    guard file.url.scheme == "https" else { throw DownloadProblem.refused(0) }
    let files = FileManager.default
    var have = size(of: part)
    if have > file.bytes {
      try? files.removeItem(at: part)
      have = 0
    }
    if have < file.bytes {
      do {
        try files.createDirectory(at: part.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !files.fileExists(atPath: part.path) { try Data().write(to: part) }
      } catch { throw DownloadProblem.notSaved }
      guard let handle = try? FileHandle(forWritingTo: part) else { throw DownloadProblem.notSaved }
      try await Transfer(file, handle: handle, have: have, progress: progress).run(configuration)
    }
    try Task.checkCancellation()
    guard try await isWhole(part, file) else {
      try? files.removeItem(at: part)
      throw DownloadProblem.wrongFile
    }
  }

  /// Off the caller's actor: hashing the largest file takes most of a second.
  @concurrent private static func isWhole(_ part: URL, _ file: PinnedFile) async throws -> Bool {
    try size(of: part) == file.bytes && ModelStore.sha256(of: part) == file.sha256
  }

  public static func size(of file: URL) -> Int {
    ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int) ?? 0
  }
}

/// One request, writing what comes to the part file as it comes.
private final class Transfer: NSObject, URLSessionDataDelegate, Sendable {
  private struct State {
    var received: Int
    var problem: DownloadProblem?
    var waiting: CheckedContinuation<Void, any Error>?
    /// How it ended, if that came before anybody waited: a task cancelled at once can.
    var ended: Result<Void, any Error>?
  }

  private let file: PinnedFile
  private let handle: FileHandle
  private let have: Int
  private let progress: @Sendable (Int) -> Void
  private let state: Mutex<State>

  init(_ file: PinnedFile, handle: FileHandle, have: Int, progress: @escaping @Sendable (Int) -> Void) {
    (self.file, self.handle, self.have, self.progress) = (file, handle, have, progress)
    state = Mutex(State(received: have))
  }

  func run(_ configuration: URLSessionConfiguration) async throws {
    // The delegate's queue is serial, so the writes keep their order.
    let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    defer {
      session.finishTasksAndInvalidate()
      try? handle.close()
    }
    var request = URLRequest(url: file.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
    // Plain bytes: a compressed answer would not match the size or the range.
    request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
    if have > 0 { request.setValue("bytes=\(have)-", forHTTPHeaderField: "Range") }
    let task = session.dataTask(with: request)
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        let ended = state.withLock { state in
          if state.ended == nil { state.waiting = continuation }
          return state.ended
        }
        if let ended { return continuation.resume(with: ended) }
        task.resume()
      }
    } onCancel: {
      task.cancel()
    }
  }

  private func fail(_ problem: DownloadProblem) {
    state.withLock { if $0.problem == nil { $0.problem = problem } }
  }

  // With completion handlers: Swift 6.4's compiler crashes on the `async` forms of these two in this module.

  /// Hugging Face and GitHub both send the download on to another host. Never to one without https.
  func urlSession(
    _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(request.url?.scheme == "https" ? request : nil)
  }

  func urlSession(
    _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
  ) {
    completionHandler(accepts(response as? HTTPURLResponse) ? .allow : .cancel)
  }

  private func accepts(_ answer: HTTPURLResponse?) -> Bool {
    switch answer?.statusCode {
    case 206 where answer?.value(forHTTPHeaderField: "Content-Range")?.hasPrefix("bytes \(have)-") == true:
      return true
    case 200:
      // The whole file from its start, whatever was asked for.
      do {
        try handle.truncate(atOffset: 0)
        state.withLock { $0.received = 0 }
        return true
      } catch { fail(.notSaved) }
    case let status: fail(.refused(status ?? 0))
    }
    return false
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    let before = state.withLock { $0.problem == nil ? $0.received : nil }
    guard let before else { return }
    guard before + data.count <= file.bytes else {
      fail(.wrongFile)
      return dataTask.cancel()
    }
    do {
      try handle.seek(toOffset: UInt64(before))
      try handle.write(contentsOf: data)
    } catch {
      fail(.notSaved)
      return dataTask.cancel()
    }
    state.withLock { $0.received = before + data.count }
    progress(before + data.count)
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
    let dropped = error != nil
    let (waiting, ended) = state.withLock { state in
      let problem = state.problem ?? (dropped || state.received < file.bytes ? .interrupted : nil)
      let ended: Result<Void, any Error> = problem.map { .failure($0) } ?? .success(())
      defer { state.waiting = nil }
      state.ended = ended
      return (state.waiting, ended)
    }
    waiting?.resume(with: ended)
  }
}
