import Foundation
import Safety
import Synchronization

/// The notebook, and whether the owner has it on (plan 68): shared by Settings and every session's tools. Off, nothing
/// is read, kept or watched for.
nonisolated final class NotebookSetting: Sendable {
  let book: Notebook
  private struct State {
    var on: Bool
    /// The file as last read, and its date then: it is read again only when it has changed.
    var read: (date: Date, lines: [Notebook.Line])?
    var unreadable = false
  }
  private let state: Mutex<State>
  private let saved: @Sendable (Bool) -> Void

  /// `saved` is told when a question turned the notebook on, so the choice is kept.
  init(on: Bool, book: Notebook = .standard, saved: @escaping @Sendable (Bool) -> Void = { _ in }) {
    self.book = book
    self.saved = saved
    state = Mutex(State(on: on))
  }

  var isOn: Bool { state.withLock { $0.on } }

  /// The owner's switch in Settings.
  func set(_ on: Bool) { state.withLock { $0.on = on } }

  /// What it says now, the owner's own edits included; nothing while off.
  var lines: [Notebook.Line] { state.withLock { $0.on ? all(&$0) : [] } }

  /// What it says, on or off: for the list in Settings.
  var written: [Notebook.Line] { state.withLock { all(&$0) } }

  /// The file is there and can't be read, so what it says may not be held to. For Settings.
  var isUnreadable: Bool {
    state.withLock { state in
      _ = all(&state)
      return state.unreadable
    }
  }

  /// The words of the "never" lines, for the safety rules.
  var nevers: [String] { lines.compactMap { $0.kind == .never ? $0.watch : nil } }

  /// Keeps a line. The owner has just pressed Return for it, so a notebook that was off is on from now.
  func add(_ line: Notebook.Line) throws(Notebook.Failure) {
    let turnedOn = try change { state throws(Notebook.Failure) in
      try book.add(line)
      defer { state.on = true }
      return !state.on
    }
    if turnedOn { saved(true) }
  }

  func remove(_ line: Notebook.Line) throws(Notebook.Failure) {
    try change { _ throws(Notebook.Failure) in try book.remove(line) }
  }

  func deleteAll() throws(Notebook.Failure) {
    try change { _ throws(Notebook.Failure) in try book.deleteAll() }
  }

  /// One change at a time, so two at once can't lose a line.
  private func change<T: Sendable>(
    _ work: (inout State) throws(Notebook.Failure) -> T
  ) throws(Notebook.Failure) -> T {
    try state.withLock { state throws(Notebook.Failure) in
      let result = try work(&state)
      // Read afresh, but only once the change went through: a file that can't be read keeps what it last said.
      state.read = nil
      return result
    }
  }

  /// A file that can't be read just now counts as it last was, so a "never" isn't lost to a bad moment.
  private func all(_ state: inout State) -> [Notebook.Line] {
    guard FileManager.default.fileExists(atPath: book.file.path) else {
      (state.read, state.unreadable) = (nil, false)
      return []
    }
    let found = try? FileManager.default.attributesOfItem(atPath: book.file.path)[.modificationDate] as? Date
    if let read = state.read, let date = found ?? nil, read.date == date { return read.lines }
    guard let date = found ?? nil, let lines = try? book.lines() else {
      if !state.unreadable { Log.app.error("the notebook can't be read") }
      state.unreadable = true
      return state.read?.lines ?? []
    }
    (state.read, state.unreadable) = ((date, lines), false)
    return lines
  }
}
