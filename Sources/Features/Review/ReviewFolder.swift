import Foundation

/// One review on disk (plan 106): `review.md` for people, `review.json` for Sosia, and `pictures`. The one place where Sosia
/// writes pictures of the screen to disk; only the owner's account can read them, and they stay until the owner deletes them.
nonisolated struct ReviewFolder: Sendable, Equatable {
  static let home = URL.applicationSupportDirectory.appending(path: "Sosia/Reviews", directoryHint: .isDirectory)

  let url: URL
  var pictures: URL { url.appending(path: "pictures", directoryHint: .isDirectory) }
  private var list: URL { url.appending(path: "review.json") }

  init(url: URL) { self.url = url }

  /// A new one, named for its day; a second on the same day has a number.
  static func make(for day: Date, in home: URL = home) throws -> ReviewFolder {
    let name = "Review " + day.formatted(.iso8601.year().month().day())
    let files = FileManager.default
    try files.createDirectory(at: home, withIntermediateDirectories: true, attributes: closed)
    for number in 1...999 {
      let folder = ReviewFolder(
        url: home.appending(path: number == 1 ? name : "\(name) \(number)", directoryHint: .isDirectory))
      // Making it is the test of whether it is free.
      do {
        try files.createDirectory(at: folder.url, withIntermediateDirectories: false, attributes: closed)
      } catch CocoaError.fileWriteFileExists { continue }
      try files.createDirectory(at: folder.pictures, withIntermediateDirectories: false, attributes: closed)
      return folder
    }
    throw CocoaError(.fileWriteFileExists)
  }

  func save(_ review: Review) throws {
    let coder = JSONEncoder()
    coder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try write(try coder.encode(review), to: list)
    try write(Data(review.markdown.utf8), to: url.appending(path: "review.md"))
  }

  func read() throws -> Review { try JSONDecoder().decode(Review.self, from: Data(contentsOf: list)) }

  /// Its name in `pictures`: "03.jpg", "03-closer.jpg".
  func keep(_ jpeg: Data, for id: Int, _ part: String? = nil) throws -> String {
    let name = Self.name(id, part)
    try write(jpeg, to: pictures.appending(path: name))
    return name
  }

  func has(_ id: Int, _ part: String) -> Bool {
    FileManager.default.fileExists(atPath: pictures.appending(path: Self.name(id, part)).path)
  }

  private static func name(_ id: Int, _ part: String?) -> String {
    String(format: "%02d", id) + (part.map { "-\($0)" } ?? "") + ".jpg"
  }

  func remove(_ names: [String]) {
    for name in names where !name.contains("/") {
      try? FileManager.default.removeItem(at: pictures.appending(path: name))
    }
  }

  /// All reviews there are, the newest first.
  static func all(in home: URL = home) -> [ReviewFolder] {
    let found = try? FileManager.default.contentsOfDirectory(
      at: home, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
    return (found ?? []).map(ReviewFolder.init).compactMap { folder in
      (try? folder.read()).map { (folder, $0.began) }
    }.sorted { $0.1 > $1.1 }.map(\.0)
  }

  private static var closed: [FileAttributeKey: Any] { [.posixPermissions: 0o700] }

  private func write(_ data: Data, to file: URL) throws {
    try data.write(to: file, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
  }
}
