import Darwin
import Foundation
import Synchronization
import os

/// The socket a coding program's hook writes to (plan 31): a Unix socket in Sosia's own folder, owner-only. One JSON
/// object per connection, at most `sizeLimit` bytes, read for at most `timeLimit`. Anything else is dropped. The
/// program's words are never logged.
nonisolated final class HookListener: Sendable {
  /// Codex's notice holds the whole change it asks about, so it can be long.
  static let sizeLimit = 4 * 1024 * 1024
  static let timeLimit: Duration = .seconds(2)

  enum Failure: Error, Equatable {
    case pathTooLong
    case notASocket
    case system(String)
  }

  private struct Open: Sendable {
    var fd: Int32
    // A dispatch source is thread-safe; it is only kept here to cancel it.
    nonisolated(unsafe) var source: any DispatchSourceRead
  }

  private let tool: CodingTool
  private let socket: URL
  private let heard: @Sendable (HookNotice) -> Void
  private let open = Mutex<Open?>(nil)
  /// Held across a whole start or stop, so two at once can't open two sockets.
  private let gate = Mutex(())
  private let queue = DispatchQueue(label: "app.sosia.hooks")
  private static let log = Log.hooks

  init(tool: CodingTool, socket: URL, heard: @escaping @Sendable (HookNotice) -> Void) {
    self.tool = tool
    self.socket = socket
    self.heard = heard
  }

  var isListening: Bool { open.withLock { $0 != nil } }

  /// Opens the socket. A socket left by an earlier run is replaced; any other file there is left alone.
  func start() throws(Failure) {
    try gate.withLock { _ throws(Failure) in try startHeld() }
  }

  private func startHeld() throws(Failure) {
    guard !isListening else { return }
    let path = socket.path
    let folder = socket.deletingLastPathComponent()
    do {
      try FileManager.default.createDirectory(
        at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
    } catch {
      throw .system("the hooks folder wasn't made")
    }
    var address = sockaddr_un()
    let bytes = Array(path.utf8)
    guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { throw .pathTooLong }
    var info = stat()
    if lstat(path, &info) == 0 {
      guard info.st_mode & S_IFMT == S_IFSOCK else { throw .notASocket }
      unlink(path)
    }
    let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw .system("no socket") }
    _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
    _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
    address.sun_family = sa_family_t(AF_UNIX)
    address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    withUnsafeMutableBytes(of: &address.sun_path) { raw in
      raw.copyBytes(from: bytes)
      raw[bytes.count] = 0
    }
    let bound = withUnsafePointer(to: &address) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
    guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 8) == 0 else {
      close(fd)
      unlink(path)
      throw .system("the socket didn't open")
    }
    let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
    source.setEventHandler { [weak self] in self?.acceptAll(fd) }
    source.setCancelHandler { close(fd) }
    open.withLock { $0 = Open(fd: fd, source: source) }
    source.resume()
    Self.log.info("listening for the \(self.tool.rawValue, privacy: .public) hook")
  }

  /// Closes the socket and takes its file away.
  func stop() {
    gate.withLock { _ in stopHeld() }
  }

  private func stopHeld() {
    guard
      let open = open.withLock({ open in
        defer { open = nil }; return open
      })
    else { return }
    open.source.cancel()
    unlink(socket.path)
  }

  /// Takes each waiting connection in turn, on the listener's own queue, so notices keep their order. The
  /// connection closes before the notice is routed: the hook's `nc` waits for it, and the program with it.
  private func acceptAll(_ listener: Int32) {
    while true {
      let client = accept(listener, nil, nil)
      guard client >= 0 else {
        switch errno {
        case EAGAIN, EWOULDBLOCK: return
        case EINTR, ECONNABORTED: continue
        default:
          // Out of files, say: wait a little, so the source firing again doesn't spin.
          Self.log.error("a hook connection wasn't accepted: errno \(errno, privacy: .public)")
          usleep(100_000)
          return
        }
      }
      let data = Self.read(client)
      close(client)
      guard let data else {
        Self.log.info("dropped a hook message: too long, too slow or not the owner's")
        continue
      }
      guard let notice = HookNotice(json: data, tool: tool) else {
        Self.log.info("dropped a hook message that isn't a notice")
        continue
      }
      heard(notice)
    }
  }

  /// The connection's bytes up to its end, or nil: from another user, too long or too slow.
  static func read(_ client: Int32) -> Data? {
    var uid: uid_t = 0
    var gid: gid_t = 0
    guard getpeereid(client, &uid, &gid) == 0, uid == getuid() else { return nil }
    _ = fcntl(client, F_SETFL, fcntl(client, F_GETFL) & ~O_NONBLOCK)
    var one: Int32 = 1
    _ = setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
    let deadline = ContinuousClock.now + timeLimit
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 8 * 1024)
    while true {
      let left = deadline - .now
      guard left > .zero else { return nil }
      let (seconds, attoseconds) = left.components
      var wait = timeval(tv_sec: Int(seconds), tv_usec: Int32(max(1, attoseconds / 1_000_000_000_000)))
      _ = setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
      let count = buffer.withUnsafeMutableBytes { recv(client, $0.baseAddress, $0.count, 0) }
      if count == 0 { return data.isEmpty ? nil : data }
      guard count > 0 else {
        if errno == EINTR { continue }
        return nil
      }
      data.append(contentsOf: buffer[0..<count])
      guard data.count <= sizeLimit else { return nil }
    }
  }
}
