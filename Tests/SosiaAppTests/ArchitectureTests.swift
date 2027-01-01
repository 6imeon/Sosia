import Foundation
import Testing

/// A folder uses what is below it, never what is above: App, Features, Core, Base (plan 86). The compiler sees to it between
/// libraries. The app and its features are one target, so this does.
@Suite nonisolated struct ArchitectureTests {
  /// What each feature may use of the others. Lines go one way: a feature is listed after all it uses.
  private static let mayUse: KeyValuePairs<String, Set<String>> = [
    "Shared": [],
    "Coding": ["Shared"],
    "Review": ["Shared"],
    "Presenting": ["Shared"],
    "Watching": ["Shared"],
    "Diagram": ["Shared"],
    "Sketching": ["Diagram", "Shared"],
    "Memory": ["Shared"],
    "Home": ["Memory", "Shared"],
    "Connectors": ["Home", "Memory", "Shared"],
    "Routines": ["Home", "Memory", "Shared"],
    "Jobs": ["Coding", "Memory", "Routines", "Shared"],
    "Learning": ["Jobs", "Shared"],
    "Help": ["Coding", "Connectors", "Shared"],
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

    let loose = try FileManager.default.contentsOfDirectory(atPath: Self.sources.appending(path: "Features").path)
    #expect(!loose.contains { $0.hasSuffix(".swift") }, "a file in Features belongs in a feature's folder")
    let files =
      try Self.files(in: "App/SosiaApp", as: "App") + features.flatMap { try Self.files(in: "Features/\($0)", as: $0) }
    #expect(files.count > 100)
    // Where each type is written. One name in two folders can't be told apart, so it is left out.
    var homes: [Substring: Set<String>] = [:]
    let type =
      /(?m)^(?:(?:public|nonisolated|final|indirect|@\w+(?:\([^)\n]*\))?) )*(?:struct|class|enum|actor|protocol|typealias) (\w+)/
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

  @Test func codeInsideATextCounts() {
    let code = Self.code(
      in: #"""
        // Talk
        let a = "Home \(Host.said((x, "Jobs")) ?? "Memory \(y)") \" Diagram"; let b = "https://x"; Coding()
        """#)
    let words = Set(code.split { !$0.isLetter })
    #expect(words == ["let", "a", "Host", "said", "x", "y", "b", "Coding"])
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
      File(
        folder: folder, name: url.lastPathComponent, code: Self.code(in: try String(contentsOf: url, encoding: .utf8)))
    }
  }

  /// A file without its comments and texts, which may name anything. The code inside a text's `\( )` stays.
  private static func code(in text: String) -> String {
    var code = ""
    /// Open texts, by how many quotes end them, each with the brackets open in its code; nil while in its words.
    var texts: [(quotes: Int, brackets: Int?)] = []
    var rest = Substring(text)
    while let next = rest.first {
      if let last = texts.last, last.brackets == nil {
        if rest.hasPrefix("\\(") {
          texts[texts.count - 1].brackets = 0
          code += " "
          rest = rest.dropFirst(2)
        } else if next == "\n", last.quotes == 1 {
          // A quote in a pattern opened no text: such a one ends with its line.
          texts.removeLast()
        } else if rest.hasPrefix(String(repeating: "\"", count: last.quotes)) {
          texts.removeLast()
          code += " "
          rest = rest.dropFirst(last.quotes)
        } else {
          rest = rest.dropFirst(next == "\\" ? 2 : 1)
        }
        continue
      }
      if rest.hasPrefix("//") {
        rest = rest.drop { $0 != "\n" }
      } else if next == "\"" {
        texts.append((rest.hasPrefix("\"\"\"") ? 3 : 1, nil))
        rest = rest.dropFirst(texts[texts.count - 1].quotes)
      } else {
        if let brackets = texts.last?.brackets {
          if next == "(" { texts[texts.count - 1].brackets = brackets + 1 }
          if next == ")" { texts[texts.count - 1].brackets = brackets == 0 ? nil : brackets - 1 }
        }
        code.append(next)
        rest = rest.dropFirst()
      }
    }
    return code
  }
}
