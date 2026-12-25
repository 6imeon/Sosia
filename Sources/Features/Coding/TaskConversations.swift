import CryptoKit
import Foundation
import Synchronization

/// Which conversation in Codex is a task's own (plan 52, docs/research/openai-and-any-model.md §7.1). Its windows don't
/// say. So a task's message is marked just before it is typed, and Codex's hook gives the conversation's id when that
/// message is sent. Only salted hashes are written down, never the words.
nonisolated final class TaskConversations: Sendable {
  /// Shorter than this, in letters and digits, the owner may well send the same: "yes", "carry on". Such a text only
  /// says that a task is still in the conversation it was known to be in.
  static let shortest = 16
  /// A draft longer than this is no longer kept whole.
  private static let longestDraft = 100_000

  /// What a task has typed since a message of its was last seen sent.
  private struct Draft {
    var text = ""
    var marks: Set<String> = []
    var shortMarks: Set<String> = []
  }

  private struct State {
    var drafts: [Int: Draft] = [:]
    /// Each task's conversation, as last matched.
    var sessions: [Int: String] = [:]
    /// Which start of a task with this id is the live one: ids are used again once the board is cleared.
    var tokens: [Int: UUID] = [:]
    /// A turn's end has been heard from the program in this run, so its notices do come.
    var hearsEnds = false
  }

  /// Read by the hook's script: the salt, then a mark a line. There only while a message is waited for.
  private let file: URL
  private let isWanted: @Sendable () -> Bool
  private let salt = SymmetricKey(size: .bits128).withUnsafeBytes { TaskConversations.hex($0) }
  private let state = Mutex(State())

  /// `isWanted` says whether the program has Sosia's hook: without it nothing reads the file.
  init(
    file: URL = CodingHook.standard(.codex).marks,
    isWanted: @escaping @Sendable () -> Bool = { CodingHook.standard(.codex).isAdded }
  ) {
    self.file = file
    self.isWanted = isWanted
    // One left by an earlier run holds nobody's marks.
    try? FileManager.default.removeItem(at: file)
  }

  /// A task starts. Gives what `end` needs.
  func begin(_ task: Int) -> UUID {
    let token = UUID()
    state.withLock { state in
      state.drafts[task] = nil
      state.sessions[task] = nil
      state.tokens[task] = token
    }
    return token
  }

  /// A task ended. A late end leaves alone a new task that has its id by now.
  func end(_ task: Int, _ token: UUID) {
    state.withLock { state in
      guard state.tokens[task] == token else { return }
      state.tokens[task] = nil
      state.sessions[task] = nil
      if state.drafts.removeValue(forKey: task) != nil { write(state) }
    }
  }

  /// A task is about to type this. Marked before it is typed, as a line end in it can send it at once. Until it is seen
  /// sent, the task may be in another conversation than before.
  func willType(_ text: String, by task: Int) {
    guard isWanted() else { return }
    state.withLock { state in
      var draft = state.drafts[task] ?? Draft()
      draft.text = draft.text.utf8.count + text.utf8.count <= Self.longestDraft ? draft.text + text : text
      // Alone, with what was typed before it, and each line: any of them may be what is sent.
      let parts = [text, draft.text] + text.split(whereSeparator: \.isNewline).map(String.init)
      for plain in Set(parts.map(Self.plain)) where !plain.isEmpty {
        if plain.count >= Self.shortest {
          draft.marks.insert(mark(plain))
        } else if state.sessions[task] != nil {
          draft.shortMarks.insert(mark(plain))
        }
      }
      state.drafts[task] = draft
      write(state)
    }
  }

  /// The hook saw a marked message sent: that conversation is the task's. The same text from two tasks says nothing
  /// about either.
  func sent(_ mark: String, in session: String) {
    state.withLock { state in
      let tasks = state.drafts.filter { task, draft in
        draft.marks.contains(mark) || (draft.shortMarks.contains(mark) && state.sessions[task] == session)
      }
      guard tasks.count == 1, let task = tasks.first?.key else { return }
      state.sessions[task] = session
      state.drafts[task] = nil
      write(state)
    }
  }

  /// The tasks in a conversation: two may write in one.
  func tasks(in session: String) -> [Int] {
    state.withLock { $0.sessions.filter { $0.value == session }.keys.sorted() }
  }

  /// The task's conversation is known, and it has typed nothing since that wasn't seen sent there.
  func isMatched(_ task: Int) -> Bool {
    state.withLock { $0.sessions[task] != nil && $0.drafts[task] == nil }
  }

  /// A turn's end was heard.
  func heardEnd() { state.withLock { $0.hearsEnds = true } }

  /// Its own conversation's notices will wake the task, so what changes in the app's window is most likely the owner's.
  func canRelyOnNotices(_ task: Int) -> Bool { isMatched(task) && state.withLock { $0.hearsEnds } }

  /// Held under the lock, so the file always says what the state does.
  private func write(_ state: State) {
    let marks = state.drafts.values.reduce(into: Set<String>()) { $0.formUnion($1.marks.union($1.shortMarks)) }
    let manager = FileManager.default
    guard !marks.isEmpty else {
      try? manager.removeItem(at: file)
      return
    }
    // Written beside it and moved over it, so the script never reads half, and nobody else can read any.
    let new = file.appendingPathExtension("new")
    try? manager.removeItem(at: new)
    let text = ([salt] + marks.sorted()).joined(separator: "\n") + "\n"
    guard manager.createFile(atPath: new.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600])
    else { return Log.hooks.error("a task's marks weren't written") }
    if rename(new.path, file.path) != 0 { Log.hooks.error("a task's marks weren't written") }
  }

  /// The text without ASCII spaces and punctuation, no-break spaces, and curly quotes, dashes and the rest of that block
  /// (U+2000 to U+203F), which the prompt box can change: a list comes back spaced its own way. The script does the same.
  static func plain(_ text: String) -> [UInt8] {
    text.unicodeScalars.filter { scalar in
      switch scalar {
      case "0"..."9", "A"..."Z", "a"..."z": true
      case "\u{A0}", "\u{2000}"..."\u{203F}": false
      default: !scalar.isASCII
      }
    }.flatMap { Array(String($0).utf8) }
  }

  private func mark(_ plain: [UInt8]) -> String { Self.hex(SHA256.hash(data: Array(salt.utf8) + plain)) }

  private static func hex(_ bytes: some Sequence<UInt8>) -> String {
    let digits = Array("0123456789abcdef")
    return String(bytes.flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 15)]] })
  }
}
