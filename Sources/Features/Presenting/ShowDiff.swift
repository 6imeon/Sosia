import Foundation

/// What Sosia changed in a scene, line by line (plan 111), for the owner to keep or to undo.
nonisolated enum ShowDiff {
  enum Kind: Equatable, Sendable {
    case same
    case changed(was: Show.Beat)
    case added
    /// It stood here. The row's beat is the one that is gone.
    case removed
  }

  struct Row: Equatable, Sendable {
    var kind: Kind
    var beat: Show.Beat
    /// Its place in the lines now, and in those before. For one that isn't there: where it would go.
    var now: Int
    var was: Int

    var isChange: Bool { kind != .same }
  }

  private static func plain(_ beat: Show.Beat) -> Show.Beat {
    var beat = beat
    beat.fixed = nil
    return beat
  }

  static func rows(was: [Show.Beat], now: [Show.Beat]) -> [Row] {
    let gone = Set(
      now.map(plain).difference(from: was.map(plain)).compactMap { change -> Int? in
        if case .remove(let offset, _, _) = change { offset } else { nil }
      })
    let new = Set(
      now.map(plain).difference(from: was.map(plain)).compactMap { change -> Int? in
        if case .insert(let offset, _, _) = change { offset } else { nil }
      })
    var rows: [Row] = []
    var (i, j) = (0, 0)
    while i < was.count || j < now.count {
      switch (i < was.count && gone.contains(i), j < now.count && new.contains(j)) {
      // One for one: the same line in other words.
      case (true, true):
        rows.append(Row(kind: .changed(was: was[i]), beat: now[j], now: j, was: i))
        (i, j) = (i + 1, j + 1)
      case (true, false):
        rows.append(Row(kind: .removed, beat: was[i], now: j, was: i))
        i += 1
      case (false, true):
        rows.append(Row(kind: .added, beat: now[j], now: j, was: i))
        j += 1
      case (false, false):
        guard i < was.count, j < now.count else { return rows }
        rows.append(Row(kind: .same, beat: now[j], now: j, was: i))
        (i, j) = (i + 1, j + 1)
      }
    }
    return rows
  }

  /// The change taken back out of the lines as they are now.
  static func undo(_ row: Row, in now: inout [Show.Beat]) {
    switch row.kind {
    case .same: break
    case .changed(let was): if now.indices.contains(row.now) { now[row.now] = was }
    case .added: if now.indices.contains(row.now) { now.remove(at: row.now) }
    case .removed: now.insert(row.beat, at: min(row.now, now.count))
    }
  }

  /// The change made in the lines as they were, so that it is no longer one.
  static func keep(_ row: Row, in was: inout [Show.Beat]) {
    switch row.kind {
    case .same: break
    case .changed: if was.indices.contains(row.was) { was[row.was] = row.beat }
    case .added: was.insert(row.beat, at: min(row.was, was.count))
    case .removed: if was.indices.contains(row.was) { was.remove(at: row.was) }
    }
  }

  /// The scene as it was before: by its title, or by its place when none came or went.
  static func before(_ index: Int, of now: Show, in was: Show) -> Int? {
    guard now.scenes.indices.contains(index) else { return nil }
    if let same = was.scenes.firstIndex(where: { $0.title == now.scenes[index].title }) { return same }
    guard was.scenes.count == now.scenes.count,
      !now.scenes.contains(where: { $0.title == was.scenes[index].title })
    else { return nil }
    return index
  }
}
