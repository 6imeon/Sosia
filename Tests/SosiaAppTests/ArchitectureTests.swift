import Foundation
import Testing

/// A folder uses what is below it, never what is above: App, Features, Core, Base (plan 86). The compiler sees to it between
/// libraries. The app and its features are one target, so this does.
@Suite nonisolated struct ArchitectureTests {
  /// What each feature may use of the others. Lines go one way: a feature is listed after all it uses.
  private static let mayUse: KeyValuePairs<String, Set<String>> = [
    "Shared": [],
    "Coding": ["Shared"],
    "Diagram": ["Shared"],
    "Memory": ["Shared"],
    "Home": ["Memory", "Shared"],
    "Connectors": ["Home", "Memory", "Shared"],
    "Routines": ["Home", "Memory", "Shared"],
    "Jobs": ["Coding", "Memory", "Routines", "Shared"],
    "Learning": ["Jobs", "Shared"],
    "Widgets": ["Memory", "Routines", "Shared"],
  ]

  private static let sources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appending(path: "Sources")

  private struct File {
    /// Its feature, or "App".
    let folder: String
    let name: String
    let code: String
  }

  @Test func featuresUseOnlyWhatIsBelowThem() throws {
    let features = Self.mayUse.map(\.key)
    #expect(try Set(Self.folders(in: "Features")) == Set(features), "a feature is missing from the list above")
    for (index, one) in Self.mayUse.enumerated() {
      #expect(one.value.isSubset(of: features[..<index]), "\(one.key) uses one that comes later")
    }

    let files =
      try Self.files(in: "App/SosiaApp", as: "App") + features.flatMap { try Self.files(in: "Features/\($0)", as: $0) }
    #expect(files.count > 100)
    // Where each type is written. One name in two folders can't be told apart, so it is left out.
    var homes: [Substring: Set<String>] = [:]
    let type =
      /(?m)^(?:(?:nonisolated|final|indirect|@\w+(?:\([^)\n]*\))?) )*(?:struct|class|enum|actor|protocol|typealias) (\w+)/
    for file in files { for match in file.code.matches(of: type) { homes[match.1, default: []].insert(file.folder) } }
    #expect(homes["SosiaToolHost"] == ["App"] && homes["Notebook"] == ["Memory"])

    let allowed = Dictionary(uniqueKeysWithValues: Self.mayUse.map { ($0.key, $0.value) })
    for file in files where file.folder != "App" {
      for word in Set(file.code.split { !$0.isLetter && !$0.isNumber && $0 != "_" }) {
        guard let home = homes[word], home.count == 1, let from = home.first, from != file.folder else { continue }
        #expect(allowed[file.folder]?.contains(from) == true, "\(file.folder)/\(file.name) uses \(word), from \(from)")
      }
    }
  }

  @Test func librariesUseOnlyWhatIsBelowThem() throws {
    let core = try Self.folders(in: "Core")
    #expect(core.contains("Brain"))
    for library in try Self.folders(in: "Base") {
      for file in try Self.files(in: "Base/\(library)", as: library) {
        for other in core { #expect(!file.code.contains("import \(other)\n"), "\(library)/\(file.name) uses \(other)") }
      }
    }
  }

  private static func folders(in path: String) throws -> [String] {
    try FileManager.default.contentsOfDirectory(
      at: sources.appending(path: path), includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles
    ).filter { try $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true }.map(\.lastPathComponent)
  }

  private static func files(in path: String, as folder: String) throws -> [File] {
    let all = try #require(
      FileManager.default.enumerator(at: sources.appending(path: path), includingPropertiesForKeys: nil))
    return try all.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.map { url in
      // Without comments and plain texts, which may name anything.
      let code = try String(contentsOf: url, encoding: .utf8)
        .replacing(/(?m)\/\/.*$/, with: "").replacing(/"(?:\\.|[^"\\\n])*"/, with: "\"\"")
      return File(folder: folder, name: url.lastPathComponent, code: code)
    }
  }
}
