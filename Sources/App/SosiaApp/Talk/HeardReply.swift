/// One reply's chunks and where each one's audio ends, so a cut-in can say what the user actually heard
/// (SPEC §6.3). Holds what the brain said: never log it.
nonisolated struct HeardReply {
  private var chunks: [(text: String, mark: Int)] = []
  /// Whether the brain has finished the reply and all of it is queued.
  private(set) var complete = false
  /// Where the reply's last audio ends, once complete.
  private var endMark: Int?

  /// `text` is empty for words the model isn't told of (plan 114).
  mutating func queued(_ text: String, mark: Int) { chunks.append((text, mark)) }

  mutating func finished(mark: Int) {
    complete = true
    endMark = mark
  }

  /// The chunks played in full by playback position `played`.
  func heard(played: Int) -> String {
    chunks.filter { $0.mark <= played && !$0.text.isEmpty }.map(\.text).joined(separator: " ")
  }

  /// Whether any of the reply is still to be heard at `played`: a chunk not yet played through, or a reply the
  /// brain hadn't finished.
  func unheard(played: Int) -> Bool {
    guard complete, let endMark else { return true }
    return played < endMark
  }

  var isEmpty: Bool { chunks.isEmpty && !hasPrivate }

  /// Some of it is words the model isn't told of (plan 114), said yet or not.
  var hasPrivate = false

  /// What was heard of it, for the recap.
  var all: String { chunks.map(\.text).filter { !$0.isEmpty }.joined(separator: " ") }
}
