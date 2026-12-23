import Foundation

/// Where a model takes a tool's picture (plan 51, docs/research/openai-and-any-model.md §8). Servers differ, and none
/// says which, so the check finds out.
public enum PicturePlace: String, Sendable, Codable {
  /// In a message after the results: many servers take only words in a result.
  case after
  /// In the result itself: some take no message of the user's straight after a result.
  case inResult
}

/// A model the owner added by provider or address (plan 51). Saved with the settings; its key is in the Keychain.
public struct AddedModel: Sendable, Equatable, Codable, Identifiable {
  public var id: ConnectionID
  public var name: String
  /// Up to `/chat/completions`.
  public var address: URL
  public var takesKey: Bool
  /// The model it was checked with.
  public var model: String
  public var pictures: PicturePlace

  public init(
    id: ConnectionID = ConnectionID(rawValue: "added-\(UUID().uuidString.lowercased())"), name: String, address: URL,
    takesKey: Bool, model: String, pictures: PicturePlace = .after
  ) {
    self.id = id
    self.name = name
    self.address = address
    self.takesKey = takesKey
    self.model = model
    self.pictures = pictures
  }

  /// A place this build doesn't know is found again by a check, rather than losing the model.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      id: try container.decode(ConnectionID.self, forKey: .id), name: try container.decode(String.self, forKey: .name),
      address: try container.decode(URL.self, forKey: .address),
      takesKey: try container.decode(Bool.self, forKey: .takesKey),
      model: try container.decode(String.self, forKey: .model),
      pictures: (try? container.decode(PicturePlace.self, forKey: .pictures)) ?? .after)
  }

  /// Where it runs, for its row: "On this Mac, at localhost:11434".
  public func place(model: String) -> String {
    guard Self.isThisMac(address) else { return "At \(Self.shown(address))" }
    return Self.runsElsewhere(model)
      ? "Through the program on this Mac, on its maker's servers" : "On this Mac, at \(Self.shown(address))"
  }

  /// Where the owner's words and screen go, for the line they read before adding it.
  public static func destination(_ address: URL, model: String) -> String {
    words(address, model: model) + " Research on the web uses another connection, if one that can search is ready."
  }

  private static func words(_ address: URL, model: String) -> String {
    guard isThisMac(address) else { return "Your words and pictures of your screen will go to \(shown(address))." }
    guard !runsElsewhere(model) else {
      return "The program on this Mac sends this model's work to its maker's servers: your words and pictures of your "
        + "screen too."
    }
    return "Your words and pictures of your screen go to the program at \(shown(address)), on this Mac."
  }

  /// Ollama lists models of its maker's servers beside those on the Mac: "qwen3.5:cloud", "gpt-oss:120b-cloud".
  static func runsElsewhere(_ model: String) -> Bool { model.hasSuffix(":cloud") || model.hasSuffix("-cloud") }

  /// "openrouter.ai", or with its port "localhost:11434".
  static func shown(_ address: URL) -> String {
    (address.host() ?? address.absoluteString) + (address.port.map { ":\($0)" } ?? "")
  }

  static func isThisMac(_ address: URL) -> Bool {
    ["localhost", "127.0.0.1", "::1"].contains(address.host(percentEncoded: false)?.lowercased())
  }

  public enum AddressProblem: Error, Equatable {
    case notAnAddress
    /// `http` to another machine: a key and pictures of the screen would cross the network in the open.
    case notSecret

    public var words: String {
      switch self {
      case .notAnAddress: "That isn't a web address. It looks like https://example.com/v1."
      case .notSecret: "The address must start with https, unless the model runs on this Mac."
      }
    }
  }

  /// The address as typed or pasted. The whole address of a request does too: its end is taken off.
  public static func address(_ typed: String) throws(AddressProblem) -> URL {
    var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    if !text.contains("://") {
      let isLocal = ["localhost", "127.0.0.1", "[::1]"].contains { text.lowercased().hasPrefix($0) }
      text = (isLocal ? "http://" : "https://") + text
    }
    while text.hasSuffix("/") { text.removeLast() }
    if text.hasSuffix("/chat/completions") { text.removeLast("/chat/completions".count) }
    guard let parts = URLComponents(string: text), let url = parts.url, let host = parts.host, !host.isEmpty,
      parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil
    else { throw .notAnAddress }
    switch parts.scheme?.lowercased() {
    case "https": return url
    case "http":
      guard isThisMac(url) else { throw .notSecret }
      return url
    default: throw .notAnAddress
    }
  }
}

/// A provider offered by name, with its address filled in (research §8).
public struct ModelProvider: Sendable, Equatable, Identifiable {
  public var name: String
  public var address: String
  public var takesKey: Bool
  /// Something to do first.
  public var advice: String?
  public var id: String { name }

  public static let all = [
    ModelProvider(name: "OpenRouter", address: "https://openrouter.ai/api/v1", takesKey: true),
    ModelProvider(name: "xAI", address: "https://api.grok.com/v1", takesKey: true),
    ModelProvider(name: "Mistral", address: "https://api.mistral.ai/v1", takesKey: true),
    ModelProvider(name: "DeepSeek", address: "https://api.deepseek.com", takesKey: true),
    ModelProvider(
      name: "Google Gemini", address: "https://generativelanguage.googleapis.com/v1beta/openai", takesKey: true),
    ModelProvider(
      name: "Ollama", address: "http://localhost:11434/v1", takesKey: false,
      advice: "Set the context length to 32k or more in Ollama's settings, or it forgets what Sosia told it."),
    ModelProvider(
      name: "LM Studio", address: "http://localhost:1234/v1", takesKey: false,
      advice: "Start its server, and load the model with a context length of 32k or more."),
  ]
}
