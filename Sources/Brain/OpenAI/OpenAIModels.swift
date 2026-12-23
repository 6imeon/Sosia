import Foundation

/// The models the owner's OpenAI key offers, from `GET /v1/models` (docs/research/openai-and-any-model.md §6.5).
///
/// The list gives names only: nothing on pictures, tools or effort. So a model is judged by its name. Every GPT from
/// 5.4 on takes pictures and Sosia's tools, and a newer one shows without an update to Sosia.
enum OpenAIModels {
  static func fetch(key: String, get: APIGet) async throws -> [ModelInfo] {
    guard let url = URL(string: "https://api.openai.com/v1/models") else { throw URLError(.badURL) }
    let (status, body) = try await get(url, key)
    guard (200..<300).contains(status) else { throw ModelListFailure(status: status) }
    guard let rows = JSONValue.parse(String(decoding: body, as: UTF8.self))?["data"]?.array else {
      throw URLError(.cannotParseResponse)
    }
    return parse(rows)
  }

  static let live: APIGet = { url, key in
    try await URLSessionTransport.get(url, headers: ["authorization": "Bearer \(key)"])
  }

  /// Newest first, and one version's models by name.
  static func parse(_ rows: [JSONValue]) -> [ModelInfo] {
    var found: [(version: Version, info: ModelInfo)] = []
    for row in rows {
      guard let id = row["id"]?.string, let model = Name(id), model.version >= Version(5, 4),
        !found.contains(where: { $0.info.value == id })
      else { continue }
      let efforts = Effort.allCases.filter { $0 != .max || model.version >= Version(5, 6) }
      found.append((model.version, ModelInfo(value: id, label: model.label, efforts: efforts)))
    }
    return found.sorted {
      $0.version == $1.version ? $0.info.value < $1.info.value : $0.version > $1.version
    }.map(\.info)
  }

  struct Version: Comparable {
    var major: Int
    var minor: Int
    init(_ major: Int, _ minor: Int) { (self.major, self.minor) = (major, minor) }
    static func < (a: Version, b: Version) -> Bool { (a.major, a.minor) < (b.major, b.minor) }
  }

  /// "gpt-6.2-sol": the version and what comes after it. Nil for anything else, such as a dated copy of a model, or
  /// one that speaks, draws, answers only slowly or is for one trade.
  struct Name {
    var version: Version
    var label: String

    private static let otherKinds: Set<String> = [
      "audio", "realtime", "image", "transcribe", "tts", "search", "codex", "chat", "instruct", "oss", "pro", "live",
      "cyber", "healthcare",
    ]

    init?(_ id: String) {
      let parts = id.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
      guard parts.count >= 2, parts[0] == "gpt" else { return nil }
      let numbers = parts[1].split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
      guard (1...2).contains(numbers.count), let major = numbers[0], let minor = numbers.count == 2 ? numbers[1] : 0
      else { return nil }
      let words = parts.dropFirst(2)
      guard
        words.allSatisfy({ word in
          !word.isEmpty && word.allSatisfy { $0.isASCII && $0.isLowercase } && !Self.otherKinds.contains(word)
        })
      else { return nil }
      version = Version(major, minor)
      label = (["GPT-\(parts[1])"] + words.map(\.capitalized)).joined(separator: " ")
    }
  }
}
