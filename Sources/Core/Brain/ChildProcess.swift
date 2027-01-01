// Ported from Lathe: shell/Sources/LatheCore/ChildProcess.swift. Same behaviour, except:
// - the lock and `@unchecked Sendable` became a `Mutex`, and the force unwrap in `writeLine` became a guard;
// - writes go through a serial queue, outside the lock, so a program that stops reading can't block the caller
//   (or the standard-error reader, which takes the same lock); a write that fails stops the program;
// - pipes made before a failed `pipe()` are closed;
// - `output(of:)`, a short read of what a program prints, is Lathe's `ClaudeCli.read`, for any program.
import Foundation
import Synchronization

/// What a brain needs from a program it talks to by lines. `ChildProcess` is the real one; tests use a fake.
public protocol LineTransport: Sendable {
  /// Whole lines of the program's standard output. Ends when the output closes.
  var lines: AsyncStream<String> { get }
  /// Queues one line, in order. False if the program's input is already closed.
  @discardableResult func writeLine(_ text: String) -> Bool
  /// Tells the program nothing more is coming, after the lines already queued.
  func closeInput()
  /// Stops the program and everything it started, at once.
  func kill()
}

/// A program started in a process group of its own, with a chosen environment and working directory. One
/// `kill()` stops it and everything it started. Foundation's `Process` can't start a child in its own group,
/// hence `posix_spawn`.
public final class ChildProcess: LineTransport {
  public let pid: pid_t
  public let lines: AsyncStream<String>

  private struct State {
    var inputEnd: Int32
    var errorText = ""
    var status: Int32?
    var waiting: [CheckedContinuation<Int32, Never>] = []
    /// What it started, once `followAll` was called.
    var tree: ProgramTree?
  }

  private let state: Mutex<State>
  /// Every write and the closing of the input run here, in order, so the input end is never closed under a write.
  private let writer = DispatchQueue(label: "app.sosia.program.input")

  public enum Failure: Error, CustomStringConvertible {
    case cannotStart(String, String)
    public var description: String {
      switch self {
      case .cannotStart(let path, let reason): "Could not start \(path): \(reason)"
      }
    }
  }

  /// Starts `executable`. Only the variables in `environment` reach it.
  public init(executable: String, arguments: [String], environment: [String: String], directory: String) throws {
    var input: [Int32] = [-1, -1]
    var output: [Int32] = [-1, -1]
    var errors: [Int32] = [-1, -1]
    guard pipe(&input) == 0, pipe(&output) == 0, pipe(&errors) == 0 else {
      let reason = String(cString: strerror(errno))
      for end in input + output + errors where end >= 0 { close(end) }
      throw Failure.cannotStart(executable, "no pipe: \(reason)")
    }
    var actions: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&actions)
    posix_spawn_file_actions_adddup2(&actions, input[0], 0)
    posix_spawn_file_actions_adddup2(&actions, output[1], 1)
    posix_spawn_file_actions_adddup2(&actions, errors[1], 2)
    posix_spawn_file_actions_addchdir(&actions, directory)  // Lathe used the `_np` name, deprecated in macOS 26.
    var attributes: posix_spawnattr_t?
    posix_spawnattr_init(&attributes)
    posix_spawnattr_setpgroup(&attributes, 0)
    var none = sigset_t()
    var all = sigset_t()
    sigemptyset(&none)
    sigfillset(&all)
    posix_spawnattr_setsigmask(&attributes, &none)
    posix_spawnattr_setsigdefault(&attributes, &all)
    // Only standard input, output and error reach the child: no other open file or socket of the app.
    posix_spawnattr_setflags(
      &attributes,
      Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_CLOEXEC_DEFAULT))
    let argv: [UnsafeMutablePointer<CChar>?] = ([executable] + arguments).map { strdup($0) } + [nil]
    let envp: [UnsafeMutablePointer<CChar>?] =
      environment.sorted { $0.key < $1.key }.map { strdup("\($0.key)=\($0.value)") } + [nil]
    var child: pid_t = 0
    let result = posix_spawn(&child, executable, &actions, &attributes, argv, envp)
    for pointer in argv + envp { free(pointer) }
    posix_spawn_file_actions_destroy(&actions)
    posix_spawnattr_destroy(&attributes)
    close(input[0])
    close(output[1])
    close(errors[1])
    guard result == 0 else {
      close(input[1])
      close(output[0])
      close(errors[0])
      throw Failure.cannotStart(executable, String(cString: strerror(result)))
    }
    pid = child
    let spawned = child
    // A write after the child has gone fails with an error instead of stopping the app.
    _ = fcntl(input[1], F_SETNOSIGPIPE, 1)
    state = Mutex(State(inputEnd: input[1]))

    let (stream, continuation) = AsyncStream<String>.makeStream()
    lines = stream
    let outputEnd = output[0]
    let errorEnd = errors[0]
    Thread.detachNewThread {
      var splitter = LineSplitter()
      var buffer = [UInt8](repeating: 0, count: 65536)
      while true {
        let count = read(outputEnd, &buffer, buffer.count)
        if count < 0 && errno == EINTR { continue }
        if count <= 0 { break }
        for line in splitter.add(Data(buffer[0..<count])) { continuation.yield(line) }
      }
      if let last = splitter.finish() { continuation.yield(last) }
      close(outputEnd)
      continuation.finish()
    }
    Thread.detachNewThread { [weak self] in
      var buffer = [UInt8](repeating: 0, count: 4096)
      while true {
        let count = read(errorEnd, &buffer, buffer.count)
        if count < 0 && errno == EINTR { continue }
        if count <= 0 { break }
        self?.keepError(Data(buffer[0..<count]))
      }
      close(errorEnd)
    }
    Thread.detachNewThread { [weak self] in
      var raw: Int32 = 0
      while waitpid(spawned, &raw, 0) < 0 && errno == EINTR {}
      let signal = raw & 0x7f
      self?.ended(signal == 0 ? (raw >> 8) & 0xff : 128 + signal)
    }
  }

  deinit {
    state.withLock { state in
      if state.inputEnd >= 0 { close(state.inputEnd) }
    }
  }

  /// Runs a program for a short read and returns what it printed, and how it ended. It is stopped after `timeout`,
  /// or when the caller gives up.
  static func output(
    of program: String, _ arguments: [String], environment: [String: String], directory: String, timeout: Duration
  ) async throws -> (text: String, status: Int32) {
    let child = try ChildProcess(
      executable: program, arguments: arguments, environment: environment, directory: directory)
    let timer = Task {
      try await Task.sleep(for: timeout)
      child.kill()
    }
    defer { timer.cancel() }
    var output: [String] = []
    for await line in child.lines { output.append(line) }
    if Task.isCancelled { child.kill() }
    return (output.joined(separator: "\n"), await child.exitStatus())
  }

  /// Waits for a program that needs no watching, and lets go of what it prints (plan 124). It is stopped, with all it
  /// started, after `limit` or as soon as the caller is cancelled. How it ended.
  func finish(within limit: Duration) async -> Int32 {
    let timer = Task {
      try await Task.sleep(for: limit)
      kill()
    }
    defer { timer.cancel() }
    return await withTaskCancellationHandler {
      for await _ in lines {}
      return await exitStatus()
    } onCancel: {
      kill()
    }
  }

  private func keepError(_ data: Data) {
    state.withLock { state in
      if state.errorText.utf8.count < 4096 { state.errorText += String(decoding: data, as: UTF8.self) }
    }
  }

  private func ended(_ code: Int32) {
    let waiters = state.withLock { state in
      state.status = code
      defer { state.waiting = [] }
      return state.waiting
    }
    for waiter in waiters { waiter.resume(returning: code) }
  }

  /// The first 4 KB of what the program wrote to its standard error. Never log it: it may hold anything.
  public var errorOutput: String { state.withLock { $0.errorText } }

  public var hasExited: Bool { state.withLock { $0.status != nil } }

  /// The exit status; 128 plus the signal's number for a program stopped by a signal.
  public func exitStatus() async -> Int32 {
    await withCheckedContinuation { continuation in
      let known: Int32? = state.withLock { state in
        if let status = state.status { return status }
        state.waiting.append(continuation)
        return nil
      }
      if let known { continuation.resume(returning: known) }
    }
  }

  @discardableResult
  public func writeLine(_ text: String) -> Bool {
    guard state.withLock({ $0.inputEnd >= 0 }) else { return false }
    let bytes = Array((text + "\n").utf8)
    writer.async { [self] in
      let end = state.withLock { $0.inputEnd }
      guard end >= 0, !Self.writeAll(bytes, to: end) else { return }
      // It no longer reads its input, so it can't be driven: stop it. Whoever reads its output sees the end.
      closeInputNow()
      kill()
    }
    return true
  }

  private static func writeAll(_ bytes: [UInt8], to end: Int32) -> Bool {
    var offset = 0
    while offset < bytes.count {
      let count = bytes.withUnsafeBytes { buffer -> Int in
        guard let base = buffer.baseAddress else { return 0 }
        return write(end, base + offset, buffer.count - offset)
      }
      if count < 0 && errno == EINTR { continue }
      if count <= 0 { return false }
      offset += count
    }
    return true
  }

  public func closeInput() {
    writer.async { [self] in closeInputNow() }
  }

  /// The same, and waits a moment for it, so that the last line is on its way even when Sosia itself is quitting.
  func closeInputAtOnce() {
    let work = DispatchWorkItem { [self] in closeInputNow() }
    writer.async(execute: work)
    _ = work.wait(timeout: .now() + .milliseconds(300))
  }

  private func closeInputNow() {
    state.withLock { state in
      if state.inputEnd >= 0 { close(state.inputEnd) }
      state.inputEnd = -1
    }
  }

  /// Stops the program and everything it started, at once. The group is stopped even after the program itself
  /// has ended, because a server it started may still be running in it. A group number can't be given to anything
  /// else while a process remains in that group.
  public func kill() {
    _ = Foundation.kill(-pid, SIGKILL)
  }

  /// `kill`, and all it started, in groups of their own or left behind by a shell (plan 87). `followAll` must have been
  /// called.
  func killAll() {
    kill()
    // Twice: one may have started another in between.
    for _ in 0..<2 {
      let programs = state.withLock { state in
        state.tree?.look(ProgramTree.all())
        return state.tree.map { Array($0.programs.values) } ?? []
      }
      for one in programs { _ = Foundation.kill(one.pid, SIGKILL) }
    }
  }

  /// Keeps count of what it starts, for `killAll`, until it ends.
  func followAll() {
    state.withLock { $0.tree = ProgramTree(root: pid) }
    Task.detached { [weak self] in
      while let self, !self.hasExited {
        self.state.withLock { $0.tree?.look(ProgramTree.all()) }
        guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
      }
    }
  }
}
