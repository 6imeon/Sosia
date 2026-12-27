import Foundation

/// One thing a coding agent does on its way, for the card of its job (plan 93). Never what it runs or searches for: that can
/// hold anything. What the agent says a command is for is its own words, and is shown (plan 102).
public enum AgentAct: Sendable, Equatable {
  /// A file, by its name alone.
  case write(String)
  case read(String)
  case look
  case run
  case runs(String)
  case searchWeb
  case readPage

  /// Said while it does it.
  public var doing: String {
    switch self {
    case .write(let path): "Writing \(Self.name(path))"
    case .read(let path): "Reading \(Self.name(path))"
    case .look: "Looking through the files"
    case .run: "Running a command"
    case .runs(let why): Self.plain(why, 80)
    case .searchWeb: "Searching the web"
    case .readPage: "Reading a web page"
    }
  }

  /// Said once it has.
  public var did: String {
    switch self {
    case .write(let path): "Wrote \(Self.name(path))"
    case .read(let path): "Read \(Self.name(path))"
    case .look: "Looked through the files"
    case .run: "Ran a command"
    case .runs(let why): "Done: \(Self.plain(why, 80)),"
    case .searchWeb: "Searched the web"
    case .readPage: "Read a web page"
    }
  }

  /// Said when it failed, or wasn't let.
  public var tried: String {
    switch self {
    case .write(let path): "Tried to write \(Self.name(path))"
    case .read(let path): "Tried to read \(Self.name(path))"
    case .look: "Tried to look through the files"
    case .run: "Tried a command"
    case .runs(let why): "Tried: \(Self.plain(why, 80)),"
    case .searchWeb: "Tried to search the web"
    case .readPage: "Tried to read a web page"
    }
  }

  private static func name(_ path: String) -> String {
    let plain = plain(path.split(separator: "/").last.map(String.init) ?? "")
    guard plain.count > 60 else { return plain.isEmpty ? "a file" : plain }
    return plain.prefix(40) + "…" + plain.suffix(19)
  }

  private static func plain(_ words: String, _ limit: Int = .max) -> String {
    let plain = String(
      String.UnicodeScalarView(
        words.unicodeScalars.filter {
          $0.properties.generalCategory != .control && $0.properties.generalCategory != .format
        }))
    return plain.count > limit ? plain.prefix(limit - 1) + "…" : plain
  }
}

/// What an agent is in the middle of, as its messages tell it.
struct ActsUnderWay {
  private var open: [String: AgentAct] = [:]

  /// Told again only when there is more to say.
  mutating func begins(_ id: String, _ act: AgentAct) -> [AgentWorkEvent] {
    guard open.updateValue(act, forKey: id) != act else { return [] }
    return [.does(id: id, act)]
  }

  /// Nothing for what was none of these.
  mutating func ends(_ id: String, isDone: Bool = true) -> [AgentWorkEvent] {
    open.removeValue(forKey: id) == nil ? [] : [.did(id: id, isDone: isDone)]
  }

  /// Another turn begins: what is still open was the last one's.
  mutating func endsAll() -> [AgentWorkEvent] { open.keys.sorted().flatMap { ends($0) } }
}
