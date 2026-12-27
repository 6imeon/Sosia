import AXKit

/// What a look shows that the one before didn't (plan 100). A control that is still there keeps its id, so a step that changes
/// little is told in a few lines in place of the whole window.
public enum SnapshotChanges {
  /// Under this many letters a whole look costs little.
  static let least = 800

  /// The lines that are new or read differently, and the ids no longer listed. Nil when the whole look serves better: another
  /// window or app, a look that ran out of time (what it lacks may still be there), controls in another order, or changes
  /// that come to over half of the whole.
  public static func render(from before: UISnapshot, to after: UISnapshot) -> String? {
    guard before.app.pid == after.app.pid, before.scope == after.scope, before.display == after.display,
      !before.partial, !after.partial, !after.nodes.isEmpty
    else { return nil }
    let whole = after.render()
    guard whole.count >= least else { return nil }

    let had = Dictionary(before.nodes.map { ($0.id, $0) }) { first, _ in first }
    let has = Set(after.nodes.map(\.id))
    // An id names one line, or the lines can't be told apart.
    guard had.count == before.nodes.count, has.count == after.nodes.count else { return nil }
    guard
      before.nodes.lazy.map(\.id).filter(has.contains).elementsEqual(
        after.nodes.lazy.map(\.id).filter { had[$0] != nil })
    else { return nil }

    var changed: [String] = []
    var new: [String] = []
    var last: ElementID?
    var isInRun = false
    for node in after.nodes {
      let line = SnapshotFormatter.line(node, display: after.display)
      if let old = had[node.id] {
        if SnapshotFormatter.line(old, display: before.display) != line { changed.append(line) }
        isInRun = false
      } else {
        if !isInRun { new.append(last.map { "after \($0):" } ?? "first:") }
        new.append(line)
        isInRun = true
      }
      last = node.id
    }
    let gone = before.nodes.map(\.id).filter { !has.contains($0) }

    var lines = [SnapshotFormatter.header(after)]
    if !changed.isEmpty { lines += ["now reads:"] + changed }
    if !new.isEmpty { lines += ["new:"] + new }
    if !gone.isEmpty { lines.append("no longer listed: " + gone.map(\.description).joined(separator: " ")) }
    if let note = SnapshotFormatter.limitNote(after) { lines.append(note) }
    let text = lines.joined(separator: "\n")
    return text.count * 2 <= whole.count ? text : nil
  }
}
