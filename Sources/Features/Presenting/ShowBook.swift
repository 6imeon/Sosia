import Foundation
import Synchronization

/// The presentations on this Mac (plan 111): one folder each, that the owner can read and delete. Which are approved is
/// kept with Sosia's settings, by what is in them, so a file changed by anybody is no longer approved.
nonisolated final class ShowBook: Sendable {
  struct Entry: Sendable, Equatable {
    var id: String
    var show: Show
    var isApproved: Bool
    var changed: Date
  }

  enum Failure: Error { case disk }

  static var home: URL {
    URL.applicationSupportDirectory.appending(path: "Sosia/Presentations", directoryHint: .isDirectory)
  }

  private let home: URL
  private let marks: Mutex<[String: String]>
  private let saved: @Sendable ([String: String]) -> Void
  /// What each may answer from: the folders and files the owner let it read for it. Not in its file, so that a file changed by
  /// anybody opens no other folder.
  private let papers: Mutex<[String: [String]]>
  private let slideMarks = Mutex<[String: String]>([:])
  private let savedPapers: @Sendable ([String: [String]]) -> Void

  init(
    home: URL = ShowBook.home, marks: [String: String] = [:],
    saved: @escaping @Sendable ([String: String]) -> Void = { _ in }, sources: [String: [String]] = [:],
    savedSources: @escaping @Sendable ([String: [String]]) -> Void = { _ in }
  ) {
    self.home = home
    self.marks = Mutex(marks)
    self.saved = saved
    papers = Mutex(sources)
    savedPapers = savedSources
  }

  func sources(_ id: String) -> [String] { papers.withLock { $0[id] ?? [] } }

  /// Only what the owner let Sosia read, or chose in its window, comes here.
  func setSources(_ id: String, _ paths: [String]) {
    savedPapers(
      papers.withLock {
        $0[id] = paths.isEmpty ? nil : paths
        return $0
      })
  }

  /// A folder's name from a title: letters and numbers only.
  static func id(for title: String) -> String {
    let words = title.lowercased().folding(options: .diacriticInsensitive, locale: nil)
      .split { !$0.isLetter && !$0.isNumber }.prefix(8).joined(separator: "-")
    return words.isEmpty ? "presentation" : String(words.prefix(60))
  }

  /// The deck as pages, beside the script.
  func slides(_ id: String) -> URL { folder(id).appending(path: "slides.pdf") }

  /// Of the script and of the pages it is about.
  private func mark(_ show: Show, _ id: String) -> String {
    show.deck == nil ? show.mark : show.mark + slidesMark(slides(id))
  }

  /// The deck's own mark, worked out once for as long as its file is the same one: it is asked for with each opening.
  private func slidesMark(_ file: URL) -> String {
    let facts = try? FileManager.default.attributesOfItem(atPath: file.path)
    guard let changed = facts?[.modificationDate] as? Date, let size = facts?[.size] as? Int,
      let number = facts?[.systemFileNumber] as? Int
    else { return "" }
    let key = "\(file.path) \(changed.timeIntervalSinceReferenceDate) \(size) \(number)"
    if let known = slideMarks.withLock({ $0[key] }) { return known }
    let mark = Slides.mark(file)
    slideMarks.withLock { $0[key] = mark }
    return mark
  }

  func pictures(_ id: String) -> ShowPictures {
    ShowPictures(folder: folder(id).appending(path: "pictures", directoryHint: .isDirectory))
  }

  // MARK: What Sosia changed

  private func beforeFile(_ id: String) -> URL { folder(id).appending(path: "before.json") }

  /// The script before Sosia changed it, until the owner has kept or undone each change.
  func before(_ id: String) -> Show? {
    (try? Data(contentsOf: beforeFile(id))).flatMap { try? JSONDecoder().decode(Show.self, from: $0) }
  }

  /// Nil: nothing is left to look at.
  func setBefore(_ id: String, _ show: Show?) {
    let file = beforeFile(id)
    guard let show, let data = try? JSONEncoder().encode(show) else {
      try? FileManager.default.removeItem(at: file)
      return
    }
    try? data.write(to: file, options: .atomic)
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
  }

  func folder(_ id: String) -> URL { home.appending(path: id, directoryHint: .isDirectory) }

  /// Keeps it, new or changed. Its approval stands only when nothing in it is another.
  /// `slides`: its deck's pages, when they are new.
  @discardableResult
  func keep(_ show: Show, as id: String? = nil, slides: URL? = nil) throws(Failure) -> Entry {
    let id = id ?? free(Self.id(for: show.title))
    let folder = folder(id)
    do {
      try FileManager.default.createDirectory(
        at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      if let slides {
        let place = self.slides(id)
        if FileManager.default.fileExists(atPath: place.path) { try FileManager.default.removeItem(at: place) }
        try FileManager.default.copyItem(at: slides, to: place)
      }
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      let file = folder.appending(path: "show.json")
      try encoder.encode(show).write(to: file, options: .atomic)
      try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    } catch { throw .disk }
    return Entry(id: id, show: show, isApproved: isApproved(show, id), changed: .now)
  }

  private func free(_ id: String) -> String {
    let taken = { FileManager.default.fileExists(atPath: self.folder($0).path) }
    return taken(id) ? (2...).lazy.map { "\(id)-\($0)" }.first { !taken($0) } ?? id : id
  }

  func read(_ id: String) -> Entry? {
    let file = folder(id).appending(path: "show.json")
    guard let data = try? Data(contentsOf: file), let show = try? JSONDecoder().decode(Show.self, from: data) else {
      return nil
    }
    let changed = (try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate]) as? Date
    return Entry(id: id, show: show, isApproved: isApproved(show, id), changed: changed ?? .distantPast)
  }

  /// The newest first.
  var all: [Entry] {
    ((try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []).compactMap(read)
      .sorted { $0.changed > $1.changed }
  }

  /// By its title, or part of it. Without one, the newest.
  func named(_ name: String?) -> Entry? {
    let all = all
    guard let name = name?.lowercased().trimmingCharacters(in: .whitespaces), !name.isEmpty else { return all.first }
    return all.first { $0.show.title.lowercased() == name || $0.id == name }
      ?? all.first { $0.show.title.lowercased().contains(name) }
  }

  private func isApproved(_ show: Show, _ id: String) -> Bool { marks.withLock { $0[id] } == mark(show, id) }

  /// Only the owner's own click comes here.
  func approve(_ entry: Entry) {
    let mark = mark(entry.show, entry.id)
    saved(
      marks.withLock {
        $0[entry.id] = mark
        return $0
      })
  }

  /// To the Bin.
  func delete(_ id: String) {
    try? FileManager.default.trashItem(at: folder(id), resultingItemURL: nil)
    setSources(id, [])
    saved(
      marks.withLock {
        $0[id] = nil
        return $0
      })
  }
}
