import Eyes
import Foundation

/// One thing that must be true once a job is done (plan 70). Sosia's own code looks, so "done" doesn't rest on the model.
nonisolated struct DoneCheck: Equatable, Sendable {
  enum Kind: String, CaseIterable, Sendable {
    /// Words the window in front must show, or must no longer show.
    case shows, gone
    /// A file or folder that must be there, or must not.
    case file
    case noFile = "no_file"
  }

  static let limit = 8
  static let names = Set(Kind.allCases.map(\.rawValue))

  var kind: Kind
  var words: String

  init(_ kind: Kind, _ words: String) { (self.kind, self.words) = (kind, words) }

  init(_ args: ToolArgs) throws {
    let given = try Kind.allCases.compactMap { kind in try args.string(kind.rawValue).map { (kind, $0) } }
    guard given.count == 1, let (kind, words) = given.first, !words.trimmingCharacters(in: .whitespaces).isEmpty else {
      throw ToolArgs.Bad(words: "bad_args: each check has exactly one of shows, gone, file or no_file")
    }
    if kind == .file || kind == .noFile, !words.hasPrefix("/"), !words.hasPrefix("~/") {
      throw ToolArgs.Bad(words: "bad_args: a file is given by its whole path, from / or ~/")
    }
    if kind == .shows || kind == .gone, !words.contains(where: { $0.isLetter || $0.isNumber }) {
      throw ToolArgs.Bad(words: "bad_args: shows and gone need words with a letter or a number in them")
    }
    self.init(kind, words)
  }

  var line: String {
    switch kind {
    case .shows: "“\(words)” shows"
    case .gone: "“\(words)” is gone"
    case .file: "\(words) is there"
    case .noFile: "\(words) is not there"
    }
  }

  var isOnScreen: Bool { kind == .shows || kind == .gone }

  /// What a look says about it. What couldn't be read is not sure, never a yes.
  func held(in snapshot: UISnapshot?) -> Checked.Held {
    guard let snapshot else { return .notSure }
    let isThere = !ControlFinder(snapshot).saying(words).isEmpty
    // The app may draw its words without telling anyone, or only part of the window was read or is in view.
    let isWhole = !snapshot.cut && !snapshot.partial && !snapshot.hasUnread && !snapshot.isThin
    return switch kind {
    case .shows: isThere ? .yes : isWhole ? .no : .notSure
    case .gone: isThere ? .no : isWhole ? .yes : .notSure
    case .file, .noFile: .notSure
    }
  }

  /// The same for the app that was worked in and the one in front, which may differ: the owner has clicked elsewhere, or
  /// the job moved to another app. Words may show in either; to be gone, they must be gone from both.
  func held(in looks: [UISnapshot?]) -> Checked.Held {
    let all = looks.map { held(in: $0) }
    guard !all.isEmpty else { return .notSure }
    if kind == .gone, all.contains(.no) { return .no }
    if kind == .shows, all.contains(.yes) { return .yes }
    return all.dropFirst().allSatisfy { $0 == all[0] } ? all[0] : .notSure
  }

  /// Whether the file is there. Only its place is looked at, never what is in it. A place that can't be looked at, or a
  /// folder that isn't there (a disk taken out, a name mistyped), says nothing about what was in it.
  func heldOnDisk() -> Checked.Held {
    let path = (words as NSString).expandingTildeInPath
    var info = stat()
    if lstat(path, &info) == 0 { return kind == .file ? .yes : .no }
    guard errno == ENOENT || errno == ENOTDIR else { return .notSure }
    if kind == .file { return .no }
    return stat((path as NSString).deletingLastPathComponent, &info) == 0 ? .yes : .notSure
  }
}

/// What came of a check.
nonisolated struct Checked: Equatable, Sendable {
  enum Held: Sendable { case yes, no, notSure }
  var check: DoneCheck
  var held: Held

  static func words(_ all: [Checked]) -> String {
    let good = all.count { $0.held == .yes }
    if good == all.count {
      return "checked: \(all.count == 1 ? "it holds" : "all \(all.count) hold"). The job is done"
    }
    let bad = all.filter { $0.held != .yes }.map { "\($0.held == .no ? "no" : "not sure"): \($0.check.line)" }
    return "checked: \(good) of \(all.count) hold.\n" + bad.joined(separator: "\n")
      + "\nThe job is not shown to be done. Look, and put right what you can, once; then call finish again. Otherwise tell "
      + "the user plainly which part is done and which isn't, or that you couldn't tell"
  }
}
