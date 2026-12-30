import AppKit
import Foundation
import PDFKit

/// The documents a presentation is made from (plan 111). The owner let Sosia read this folder or file; what looks like a key,
/// is hidden, or is only built, is left out whoever asks.
nonisolated struct ShowPapers: Sendable {
  struct Paper: Sendable, Equatable {
    /// From the folder the owner named.
    var name: String
    var text: String
    var isCut = false
  }

  static let fileLimit = 12_000
  static let callLimit = 60_000
  static let mostFiles = 400
  /// A bigger file is data, not a document.
  static let mostBytes = 40_000_000

  let root: URL
  /// The ones that say what it is come first.
  let files: [URL]
  /// Slides in the folder, each to be read by itself.
  let decks: [URL]
  /// A project's own code, what it is built with first. Never read with the documents: by name, or by a search.
  let code: [URL]

  init(_ root: URL) {
    // As the walk through it names its files.
    let real = (try? root.resourceValues(forKeys: [.canonicalPathKey]))?.canonicalPath
    let root = real.map { URL(filePath: $0) } ?? root
    self.root = root
    var isFolder: ObjCBool = false
    guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isFolder) else {
      (files, decks, code) = ([], [], [])
      return
    }
    (files, decks, code) = isFolder.boolValue ? Self.find(in: root) : (Self.mayRead(root) ? [root] : [], [], [])
  }

  static let kinds: Set = ["md", "markdown", "txt", "rst", "html", "htm", "pdf", "docx", "rtf", "csv"]
  static let codeKinds: Set = [
    "swift", "m", "h", "c", "cc", "cpp", "hpp", "cs", "java", "kt", "scala", "go", "rs", "rb", "php", "py", "ts", "tsx",
    "js", "jsx", "mjs", "vue", "svelte", "dart", "ex", "exs", "sql", "graphql", "proto", "prisma", "tf", "sh", "yml",
    "yaml", "toml",
  ]
  /// What says what a project is built with, and where it runs.
  static let builtWith: Set = [
    "package.json", "package.swift", "cargo.toml", "pyproject.toml", "go.mod", "gemfile", "composer.json", "pom.xml",
    "build.gradle", "build.gradle.kts", "dockerfile", "docker-compose.yml", "docker-compose.yaml", "compose.yml",
    "compose.yaml", "makefile", "procfile", "vercel.json", "wrangler.toml", "fly.toml", "netlify.toml", "schema.prisma",
  ]
  static let mostCode = 2_000
  /// A bigger one was made by a program.
  static let mostCodeBytes = 300_000
  /// Walked past, read or not: somebody may choose their whole home folder.
  private static let mostWalked = 60_000
  /// Built, fetched or somebody else's.
  static let skipped: Set = [
    "node_modules", "build", "dist", "out", "pods", "vendor", "deriveddata", "target", "venv", "__pycache__",
    "coverage",
    "secrets", "credentials", "keys",
  ]
  private static let secretNames = [
    "secret", "credential", "password", "passwd", "token", "apikey", "api_key", "api-key", "id_rsa", "id_ed25519",
    "private",
  ]

  static func mayRead(_ file: URL) -> Bool {
    let name = file.lastPathComponent.lowercased()
    return !name.hasPrefix(".") && kinds.contains(file.pathExtension.lowercased())
      && !secretNames.contains(where: name.contains)
  }

  static func isCode(_ file: URL) -> Bool {
    let name = file.lastPathComponent.lowercased()
    guard !name.hasPrefix("."), !secretNames.contains(where: name.contains), !name.contains(".min."),
      !name.contains("lock.")
    else { return false }
    return builtWith.contains(name) || codeKinds.contains(file.pathExtension.lowercased())
  }

  private static func find(in root: URL) -> (files: [URL], decks: [URL], code: [URL]) {
    let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
    guard
      let walk = FileManager.default.enumerator(
        at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants])
    else { return ([], [], []) }
    var (found, decks, code, walked) = ([URL](), [URL](), [URL](), 0)
    for case let file as URL in walk {
      walked += 1
      guard walked < mostWalked else { break }
      let values = try? file.resourceValues(forKeys: Set(keys))
      // A link may lead out of the folder.
      if values?.isSymbolicLink == true { continue }
      if values?.isDirectory == true {
        // Keynote may keep a deck as a folder.
        if isSlides(file) { decks.append(file) }
        if isSlides(file) || skipped.contains(file.lastPathComponent.lowercased()) || walk.level > 9 {
          walk.skipDescendants()
        }
      } else if mayRead(file), (values?.fileSize ?? 0) < mostBytes {
        if found.count < mostFiles { found.append(file) }
      } else if isSlides(file) {
        if decks.count < mostDecks { decks.append(file) }
      } else if isCode(file), (values?.fileSize ?? 0) < mostCodeBytes, code.count < mostCode {
        code.append(file)
      }
    }
    return (
      sorted(found, root), sorted(decks, root),
      sorted(code.filter(isBuiltWith), root) + sorted(code.filter { !isBuiltWith($0) }, root)
    )
  }

  private static let mostDecks = 20
  /// Not a PDF: that is a document until somebody says it is slides.
  private static func isSlides(_ file: URL) -> Bool {
    let name = file.lastPathComponent.lowercased()
    return Slides.isDeck(file) && file.pathExtension.lowercased() != "pdf" && !name.hasPrefix(".")
      && !name.hasPrefix("~$")
      && !secretNames.contains(where: name.contains)
  }

  private static func isBuiltWith(_ file: URL) -> Bool { builtWith.contains(file.lastPathComponent.lowercased()) }

  private static func sorted(_ files: [URL], _ root: URL) -> [URL] {
    files.sorted { one, other in
      let (first, second) = (rank(one, root), rank(other, root))
      return first == second ? one.path.localizedStandardCompare(other.path) == .orderedAscending : first < second
    }
  }

  /// A README at the top, then what stands near the top or in a folder of documents.
  private static func rank(_ file: URL, _ root: URL) -> Int {
    let depth = file.pathComponents.count - root.pathComponents.count
    let isReadme = file.lastPathComponent.lowercased().hasPrefix("readme")
    if isReadme { return depth }
    let folders = file.deletingLastPathComponent().pathComponents.dropFirst(root.pathComponents.count)
    let isDocs = folders.contains { ["docs", "doc", "documentation", "product", "guides"].contains($0.lowercased()) }
    let isLog = ["changelog", "license", "licence", "notice"].contains {
      file.lastPathComponent.lowercased().hasPrefix($0)
    }
    return (isDocs ? 2 : 4) + depth + (isLog ? 20 : 0)
  }

  func name(_ file: URL) -> String {
    file == root ? root.lastPathComponent : String(file.path.dropFirst(root.path.count + 1))
  }

  /// What fits in one answer, in order. `names`: only these, as `left` named them.
  func read(_ names: [String]? = nil) -> (papers: [Paper], left: [String]) {
    let wanted = names.map { names in (files + code).filter { names.contains(name($0)) } } ?? files
    var (papers, left, used) = ([Paper](), [String](), 0)
    for file in wanted {
      guard used < Self.callLimit else {
        left.append(name(file))
        continue
      }
      guard let text = Self.text(of: file).map(Self.withoutKeys), !text.isEmpty else { continue }
      let room = min(Self.fileLimit, Self.callLimit - used)
      papers.append(Paper(name: name(file), text: String(text.prefix(room)), isCut: text.count > room))
      used += min(text.count, room)
    }
    return (papers, left)
  }

  static let shapeLimit = 14_000

  /// A project in short: how much of which language, its folders, and what it is built with in its own words. Nil without code.
  func shape() -> String? {
    guard !code.isEmpty else { return nil }
    func most(_ names: [String], _ count: Int) -> String {
      Dictionary(grouping: names, by: { $0 }).mapValues(\.count).sorted { ($1.value, $0.key) < ($0.value, $1.key) }
        .prefix(count).map { "\($0.key) \($0.value)" }.joined(separator: ", ")
    }
    let folders = code.map { file in name(file).split(separator: "/").dropLast().prefix(3).joined(separator: "/") }
    var words =
      "Files of code by kind: \(most(code.map { $0.pathExtension.lowercased() }.filter { !$0.isEmpty }, 12))\n"
      + "Folders, and how many are in each: \(most(folders.map { $0.isEmpty ? "(top)" : $0 }, 40))"
    for file in code.prefix(8) where Self.isBuiltWith(file) && words.count < Self.shapeLimit {
      guard let text = Self.text(of: file).map(Self.withoutKeys) else { continue }
      words += "\n<file name=\"\(name(file))\">\n\(text.prefix(4_000))\n</file>"
    }
    return String(words.prefix(Self.shapeLimit))
  }

  static func text(of file: URL) -> String? {
    let text: String?
    switch file.pathExtension.lowercased() {
    case "pdf": text = PDFDocument(url: file)?.string
    case "docx": text = attributed(file, .officeOpenXML)
    case "rtf": text = attributed(file, .rtf)
    // By hand: AppKit's own reader would fetch what the page links to.
    case "html", "htm": text = (try? String(contentsOf: file, encoding: .utf8)).map(plain(html:))
    default: text = try? String(contentsOf: file, encoding: .utf8)
    }
    return text.map { $0.replacing(#/\n{3,}/#, with: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines) }
  }

  private static func attributed(_ file: URL, _ kind: NSAttributedString.DocumentType) -> String? {
    try? NSAttributedString(url: file, options: [.documentType: kind], documentAttributes: nil).string
  }

  static func plain(html: String) -> String {
    var text = html.replacing(#/(?is)<(script|style|svg|head)\b.*?</\1>/#, with: " ")
    text = text.replacing(#/(?i)<(br|/p|/div|/li|/h\d|/tr)[^>]*>/#, with: "\n").replacing(#/(?s)<[^>]*>/#, with: " ")
    for (code, sign) in [
      ("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&"),
    ] { text = text.replacing(code, with: sign) }
    return text.replacing(#/[ \t]{2,}/#, with: " ")
  }

  /// A line that holds a key keeps its name and loses the rest.
  static func withoutKeys(_ text: String) -> String {
    var text = text.replacing(
      #/(?s)-----BEGIN [A-Z ]*PRIVATE KEY-----.*?(-----END [A-Z ]*-----|$)/#, with: "[left out]")
    text = text.replacing(
      #/\b(sk|pk|rk|ghp|gho|ghs|glpat|xox[abps]|AKIA|ASIA|AIza|ya29|eyJ)[-_A-Za-z0-9.]{12,}/#, with: "[left out]")
    return text.replacing(
      #/(?i)\b((?:[a-z0-9]+[_-])*(?:api[_-]?key|secret|token|password|passwd|pwd)(?:[_-][a-z0-9]+)*["']?\s*[:=]\s*)["']?[^\s"',]{6,}["']?/#
    ) { "\($0.output.1)[left out]" }
  }
}
