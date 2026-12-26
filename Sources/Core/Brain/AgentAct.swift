import Foundation

/// One thing a coding agent does on its way, for the card of its job (plan 93). Never what it runs or searches for: that can
/// hold anything.
public enum AgentAct: Sendable, Equatable {
  /// A file, by its name alone.
  case write(String)
  case read(String)
  case look
  case run
  case searchWeb
  case readPage

  /// Said while it does it.
  public var doing: String {
    switch self {
    case .write(let path): "Writing \(Self.name(path))"
    case .read(let path): "Reading \(Self.name(path))"
    case .look: "Looking through the files"
    case .run: "Running a command"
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
    case .searchWeb: "Tried to search the web"
    case .readPage: "Tried to read a web page"
    }
  }

  private static func name(_ path: String) -> String {
    let name = path.split(separator: "/").last.map(String.init) ?? ""
    let plain = String(
      String.UnicodeScalarView(
        name.unicodeScalars.filter {
          $0.properties.generalCategory != .control && $0.properties.generalCategory != .format
        }))
    guard plain.count > 60 else { return plain.isEmpty ? "a file" : plain }
    return plain.prefix(40) + "…" + plain.suffix(19)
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
