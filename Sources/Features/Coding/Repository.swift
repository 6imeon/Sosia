import Brain
import CryptoKit
import Foundation
import Hands

/// Git, in a project's own folder and on this Mac only (plans 87, 88 and 90). It is never a repository further up. Nothing
/// that is set to run with a commit is run, and nothing is signed or sent. Only the owner's click lets it run a filter that a
/// project's settings name: Git LFS is one.
nonisolated enum Repository {
  /// A repository of its own. With no name set in Git, commits would carry the Mac's account and computer names: this one
  /// then gets a plain name. Without Git there is none, and the job goes on.
  static func begin(_ folder: URL) async {
    guard let git = await git() else { return }
    let run = { (words: [String]) in
      try? await ChildRun.run(git, ["-C", folder.path] + words, limit: .seconds(10), isStopped: { false })
    }
    guard await run(["init", "--quiet"])?.status == 0 else { return }
    for (key, plain) in [("user.name", "Me"), ("user.email", "me@localhost")] {
      guard let own = await run(["config", key]), own.status != 0 || own.text.isEmpty else { continue }
      _ = await run(["config", "--local", key, plain])
    }
    leaveOut(folder)
  }

  /// Keeps what is in a folder Sosia made as a version, for an agent whose fence stops it from doing so.
  /// False when it couldn't.
  static func keep(_ folder: URL, _ message: String) async -> Bool {
    guard let run = await runner(folder) else { return false }
    leaveOut(folder)
    return await commitAll(run, message) != .failed
  }

  // MARK: The owner's own

  /// How a repository is now.
  struct Look: Sendable, Equatable {
    /// Nil when nothing is committed yet.
    var commit: String?
    /// Nil when it is on none, as in the middle of a rebase.
    var branch: String?
    /// What isn't committed, without what no version keeps.
    var files: [String]
    var isClean: Bool { files.isEmpty }
    /// The same only when nothing in it has changed since.
    var fingerprint: String

    /// Where it stands: its branch and last commit.
    var head: String? { commit.flatMap { commit in branch.map { "\($0) \(commit)" } } }
  }

  /// How it is, without running anything the project's own settings name: the owner may not have said yes to it yet. Nil
  /// when that can't be told.
  static func look(_ folder: URL) async -> Look? {
    guard let run = await runner(folder), let noFilters = await withoutFilters(run),
      let status = await run(
        noFilters + [
          "--no-optional-locks", "status", "--porcelain", "--branch", "-z", "--untracked-files=all",
          "--ignore-submodules=dirty", "--",
        ] + allThatIsKept),
      status.status == 0
    else { return nil }
    let (commit, branch) = await (word(run, ["rev-parse", "--verify"]), word(run, ["symbolic-ref"]))
    var all = SHA256()
    // The first is the branch.
    let changes = status.text.split(separator: "\0").dropFirst()
    // With more than can be read, no two looks are the same.
    if status.isCut { all.update(data: Data(UUID().uuidString.utf8)) }
    all.update(data: Data(((branch ?? "") + (commit ?? "") + changes.joined(separator: "\0")).utf8))
    var files: [String] = []
    var isOldName = false
    for change in changes {
      // The name a file had follows the one it has.
      if isOldName {
        isOldName = false
        continue
      }
      isOldName = change.prefix(2).contains { "RC".contains($0) }
      files.append(String(change.dropFirst(3)))
      let file = folder.appending(path: files[files.count - 1]).path
      guard let facts = try? FileManager.default.attributesOfItem(atPath: file) else { continue }
      let changed = (facts[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
      all.update(data: Data("\(changed) \(facts[.size] ?? 0) ".utf8))
    }
    return Look(
      commit: commit, branch: branch, files: files,
      fingerprint: all.finalize().map { String(format: "%02x", $0) }.joined())
  }

  /// What was committed there since then, the newest first: each one's first line, and how long ago. Nil when that can't be
  /// told.
  static func commits(_ folder: URL, since: Date, most: Int = 12) async -> [String]? {
    guard let run = await runner(folder),
      let log = await run([
        "-c", "log.showSignature=false", "log", "-n", String(most), "--since", since.ISO8601Format(),
        "--format=%s (%cr)", "--no-color", "HEAD", "--",
      ])
    else { return nil }
    // Nothing is committed yet.
    guard log.status == 0 else { return [] }
    return log.text.split(separator: "\n").map { DataWords.plain(String($0), 160) }
  }

  private static func word(_ run: Runner, _ words: [String]) async -> String? {
    let answer = await run(words + ["--quiet", "HEAD"])
    return answer?.status == 0 ? answer?.text : nil
  }

  /// The words that switch every filter off. Nil when one has a name that can't be written so.
  private static func withoutFilters(_ run: Runner) async -> [String]? {
    guard let found = await run(["config", "--includes", "--name-only", "-z", "--get-regexp", "^filter[.]"]),
      !found.isCut
    else { return nil }
    let names = Set(
      found.text.split(separator: "\0").compactMap { $0.split(separator: ".").dropLast().joined(separator: ".") })
    guard names.allSatisfy({ !$0.contains("=") && !$0.contains("\n") }) else { return nil }
    return names.sorted().flatMap { name in
      ["-c", "\(name).clean=", "-c", "\(name).process=", "-c", "\(name).required=false"]
    }
  }

  enum Commit: Sendable, Equatable { case done, nothingNew, failed }

  /// Commits what an agent did, when the repository still stands where it did.
  static func commit(
    _ folder: URL, _ message: String, since head: String, isStopped: @escaping @Sendable () -> Bool = { false }
  ) async -> Commit {
    guard await look(folder)?.head == head, let run = await runner(folder, isStopped: isStopped) else { return .failed }
    return await commitAll(run, message)
  }

  /// Commits what is there before an agent begins, when it is still what the owner was shown. Gives where that leaves it.
  static func commitWhatIsThere(_ folder: URL, _ message: String, fingerprint: String) async -> String? {
    guard await look(folder)?.fingerprint == fingerprint, let run = await runner(folder),
      await commitAll(run, message) == .done
    else { return nil }
    return await look(folder)?.head
  }

  /// A new branch from the last commit, in a folder of its own: what isn't committed stays where it is, and isn't in it.
  struct Branch: Sendable, Equatable {
    var name: String
    var folder: URL
  }

  /// The project a copy on a branch was made from. Nil for one that is no copy. It only reads Git's own note in the copy.
  static func original(of folder: URL) -> URL? {
    let note = folder.appending(path: ".git", directoryHint: .notDirectory)
    guard let words = try? String(contentsOf: note, encoding: .utf8), words.hasPrefix("gitdir: ") else { return nil }
    let place = words.dropFirst("gitdir: ".count).trimmingCharacters(in: .whitespacesAndNewlines)
    guard let end = place.range(of: "/.git/worktrees/", options: .backwards) else { return nil }
    let root = String(place[..<end.lowerBound])
    // Newer versions of Git can write it from the copy's own folder.
    return root.hasPrefix("/") ? URL(filePath: root) : folder.appending(path: root).standardizedFileURL
  }

  /// The branch a job would get, named after its first words. Nothing is made yet.
  static func proposed(for words: String, in folder: URL, home: URL) async -> Branch? {
    guard let run = await runner(folder), await word(run, ["rev-parse", "--verify"]) != nil else { return nil }
    let wanted = slug(words)
    var (name, number) = (wanted, 2)
    // An answer other than "there is none" ends it too.
    while await run(["show-ref", "--verify", "--quiet", "refs/heads/sosia/\(name)"])?.status == 0 {
      name = "\(wanted)-\(number)"
      number += 1
    }
    return Branch(
      name: "sosia/\(name)", folder: ProjectFolder.place("\(folder.lastPathComponent) \(name)", in: home))
  }

  /// False when it couldn't, or was stopped: then neither is left behind.
  static func make(
    _ branch: Branch, from folder: URL, isStopped: @escaping @Sendable () -> Bool = { false }
  ) async -> Bool {
    // A large project takes a while.
    guard let run = await runner(folder, limit: .seconds(300), isStopped: isStopped),
      !ProjectFolder.isTaken(branch.folder), await run(["branch", branch.name, "HEAD"])?.status == 0
    else { return false }
    if await run(["worktree", "add", "--quiet", branch.folder.path, branch.name])?.status == 0 { return true }
    guard let tidy = await runner(folder) else { return false }
    _ = await tidy(["worktree", "remove", "--force", branch.folder.path])
    _ = await tidy(["branch", "--quiet", "-D", branch.name])
    return false
  }

  /// "Add a dark mode, please" is "add-a-dark-mode-please".
  static func slug(_ words: String) -> String {
    let plain = words.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    let parts = plain.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.prefix(5)
    let name = parts.reduce("") { $0.isEmpty ? String($1.prefix(36)) : ($0 + "-" + $1).count > 36 ? $0 : $0 + "-" + $1 }
    return name.isEmpty ? "change" : name
  }

  // MARK: Git

  private typealias Runner = @Sendable ([String]) async -> ChildRun.Output?

  /// What no version keeps: what is made again by building, and what may hold a key.
  private static let leftOut = [
    ".DS_Store", ".sosia/", ".build/", "node_modules/", "*.app/", ".env", ".env.local", ".env.*.local",
  ]

  /// For Git: every file but those.
  private static let allThatIsKept =
    [":(top)"] + leftOut.map { ":(top,exclude,glob)**/" + ($0.hasSuffix("/") ? $0 + "**" : $0) }

  /// Written in the repository and not in the project, so it is no file of the owner's. One they changed is left as it is.
  private static func leaveOut(_ folder: URL) {
    let file = folder.appending(path: ".git/info/exclude")
    let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    let has = old.split(separator: "\n").contains { !$0.hasPrefix("#") }
    guard !has else { return }
    try? Data((old + leftOut.joined(separator: "\n") + "\n").utf8).write(to: file)
  }

  private static func commitAll(_ run: Runner, _ message: String) async -> Commit {
    guard await run(["add", "--all", "--"] + allThatIsKept)?.status == 0 else { return .failed }
    if await run(["diff", "--cached", "--quiet"])?.status == 0 { return .nothingNew }
    return await run(["commit", "--quiet", "-m", message])?.status == 0 ? .done : .failed
  }

  /// Git fetches a commit that a partial copy lacks, with a program the project's own settings may name. Not here.
  private static let offline = ["GIT_NO_LAZY_FETCH": "1", "GIT_ALLOW_PROTOCOL": "none"]

  /// Runs Git in the folder's own repository; nil when there is none, or no Git.
  private static func runner(
    _ folder: URL, limit: Duration = .seconds(30), isStopped: @escaping @Sendable () -> Bool = { false }
  ) async -> Runner? {
    let repository = folder.appending(path: ".git").path
    guard FileManager.default.fileExists(atPath: repository), let git = await git() else { return nil }
    // What Git itself starts, such as Git LFS, is found where the owner's shell finds it.
    let path = await LoginPath.shared.value
    return { words in
      try? await ChildRun.run(
        git,
        [
          "--git-dir", repository, "--work-tree", folder.path, "-c", "core.hooksPath=/dev/null", "-c",
          "core.fsmonitor=false", "-c", "commit.gpgSign=false",
        ] + words, limit: limit, path: path, adding: offline, isStopped: isStopped)
    }
  }

  /// Apple's `git` only stands in for the real one until its tools are installed, and running it would ask to.
  private static func git() async -> String? {
    let tools = try? await ChildRun.run("/usr/bin/xcode-select", ["-p"], limit: .seconds(5), isStopped: { false })
    if tools?.status == 0 { return "/usr/bin/git" }
    let folders = (await LoginPath.shared.value ?? "").split(separator: ":").filter { $0 != "/usr/bin" }
    return folders.map { "\($0)/git" }.first { FileManager.default.isExecutableFile(atPath: $0) }
  }
}
