import Foundation

/// The models an added address lists, from `GET /models` (plan 51, docs/research/openai-and-any-model.md §8). Some
/// providers say what each can do; the check before a model is added finds out for the rest.
enum ChatModels {
  static let live: APIGet = { url, key in
    try await URLSessionTransport.get(url, headers: key.isEmpty ? [:] : ["authorization": "Bearer \(key)"])
  }

  static func fetch(_ address: URL, key: String, get: APIGet) async throws -> [ModelInfo] {
    let (status, body) = try await get(address.appending(path: "models"), key)
    guard (200..<300).contains(status) else { throw ModelListFailure(status: status) }
    let list = JSONValue.parse(String(decoding: body, as: UTF8.self))
    guard let rows = list?["data"]?.array ?? list?.array else { throw URLError(.cannotParseResponse) }
    return parse(rows)
  }

  static func parse(_ rows: [JSONValue]) -> [ModelInfo] {
    var found: [ModelInfo] = []
    for row in rows {
      guard var id = row["id"]?.string, !id.isEmpty else { continue }
      if id.hasPrefix("models/") { id.removeFirst("models/".count) }
      guard !found.contains(where: { $0.value == id }), mayDo(row, id: id) else { continue }
      let takes = Set((row["supported_parameters"]?.array ?? []).compactMap(\.string))
      found.append(
        ModelInfo(
          value: id, label: row["name"]?.string ?? row["display_name"]?.string ?? id,
          efforts: takes.contains("reasoning_effort") ? [.low, .medium, .high] : []))
    }
    return found
  }

  private static let otherKinds: Set<Substring> = [
    "embed", "embedding", "embeddings", "tts", "audio", "whisper", "image", "imagen", "veo", "moderation", "ocr",
    "live", "transcribe", "rerank",
  ]

  /// False only when the list, or the name, says it can't use tools, see pictures or write words.
  private static func mayDo(_ row: JSONValue, id: String) -> Bool {
    let shape = row["architecture"] ?? row
    if let takes = shape["input_modalities"]?.array, !takes.contains("image") { return false }
    if let gives = shape["output_modalities"]?.array, !gives.contains("text") { return false }
    if let takes = row["supported_parameters"]?.array, !takes.contains("tools") { return false }
    if row["capabilities"]?["vision"] == false || row["capabilities"]?["function_calling"] == false { return false }
    return !id.lowercased().split(whereSeparator: { "-_/:".contains($0) }).contains(where: otherKinds.contains)
  }
}
