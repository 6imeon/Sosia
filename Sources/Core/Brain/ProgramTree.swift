import Darwin

/// A program and all it started, for a coding agent's job (plan 87): its commands run in groups of their own, and one left
/// running in the background belongs to the system once the shell that started it has gone. So the tree is looked at while the
/// job runs, and what was once in it stays in it.
struct ProgramTree: Sendable {
  struct Program: Sendable, Equatable {
    var pid: pid_t
    var parent: pid_t
    var group: pid_t
    /// When it started: a number is given to another program later, but never with the same start.
    var began: Int64
  }

  let root: pid_t
  private(set) var programs: [pid_t: Program] = [:]
  private var groups: Set<pid_t> = []
  private var hasLooked = false

  init(root: pid_t) { self.root = root }

  /// Looks again. What has gone is dropped; the groups of the last look still count, as a shell may have gone since.
  mutating func look(_ all: [Program]) {
    let now = Dictionary(all.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
    var found = programs.filter { now[$0.key]?.began == $0.value.began }
    if !hasLooked, let root = now[root] { found[root.pid] = root }
    hasLooked = true
    let children = Dictionary(grouping: all, by: \.parent)
    var next = Array(found.keys)
    for one in all where groups.contains(one.group) && found[one.pid] == nil {
      found[one.pid] = one
      next.append(one.pid)
    }
    while let one = next.popLast() {
      for child in children[one] ?? [] where child.pid > 1 && found[child.pid] == nil {
        found[child.pid] = child
        next.append(child.pid)
      }
    }
    programs = found
    groups = Set(found.values.map(\.group)).filter { $0 > 1 }
  }

  /// Every program there is now. Empty when it can't be read.
  static func all() -> [Program] {
    var query = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
    var size = 0
    guard sysctl(&query, UInt32(query.count), nil, &size, nil, 0) == 0 else { return [] }
    // Room for a few that start meanwhile.
    var all = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 32)
    size = all.count * MemoryLayout<kinfo_proc>.stride
    guard sysctl(&query, UInt32(query.count), &all, &size, nil, 0) == 0 else { return [] }
    return all.prefix(size / MemoryLayout<kinfo_proc>.stride).map { one in
      let start = one.kp_proc.p_un.__p_starttime
      return Program(
        pid: one.kp_proc.p_pid, parent: one.kp_eproc.e_ppid, group: one.kp_eproc.e_pgid,
        began: Int64(start.tv_sec) * 1_000_000 + Int64(start.tv_usec))
    }
  }
}
