/// A file's name as people say it: "photo.png" is "photo dot P N G". Phonon runs the name into its ending
/// ("photo-ay-n-gee", "notes T X T"). Only Phonon is given this: Spark's rules keep a file's name as written
/// (docs/research/custom-voice.md).
enum FileNames {
  /// Endings said as words, or not spelt letter by letter. Any other in `letters` is spelt.
  private static let words: [String: String] = [
    "app": "app", "bak": "back", "conf": "conf", "doc": "doc", "docx": "doc X", "env": "env",
    "gif": "giff", "heic": "heek", "ini": "innie", "jpeg": "jay-peg", "jpg": "jay-peg", "json": "Jason",
    "key": "key", "lock": "lock", "log": "log", "numbers": "numbers",
    "pages": "pages", "sketch": "sketch", "swift": "swift", "tar": "tar", "toml": "tommel", "wav": "wav",
    "webp": "web P",
    "yaml": "yammel", "yml": "yammel", "zip": "zip",
  ]

  /// Endings that are spelt.
  private static let letters = [
    "css", "csv", "dmg", "exe", "gz", "html", "js", "jsx", "m4a", "md", "mov", "mp3", "mp4", "pdf", "pkg", "png", "ppt",
    "pptx", "psd", "py", "rtf",
    "sh", "sql", "svg", "ts", "tsx", "txt", "xls", "xlsx", "xml",
  ]

  static func respell(_ text: String) -> String {
    let text = ending.replace(text) { m in
      let written = m.group(1).lowercased()
      return " dot " + (words[written] ?? written.uppercased().map(String.init).joined(separator: " "))
    }
    return hidden.replace(text, "dot ")
  }

  /// In one case throughout: "It's done.Log out." is two sentences without their space.
  private static let endings: String = {
    let all = (letters + words.keys).sorted()
    return (all + all.map { $0.uppercased() }).joined(separator: "|")
  }()
  /// "Node.js" and its like are said without the dot, as Phonon does.
  private static let ending = Pattern(
    #"(?<=[\w)\]])(?<!\b(?i:node|next|vue|nuxt|three|react|express|d3|chart)(?=\.js\b))\.("# + endings
      + #")\b"#)
  /// ".env", ".zshrc": the name of a hidden file.
  private static let hidden = Pattern(#"(?<![^\s("'“‘])\.(?=\p{Ll}{2})"#)
}
