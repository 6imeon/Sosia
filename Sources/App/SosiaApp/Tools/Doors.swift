import Hands
import Synchronization

/// Ways to do things without clicking (plan 73), each off until the owner turns it on.
nonisolated struct Doors: Codable, Equatable, Sendable {
  var useShortcuts = false
  /// The ones the owner picked. No other is ever run.
  var shortcuts: [Shortcuts.Item] = []
  /// Reminders and the calendar: read a day, add new ones.
  var planner = false
  var files = false
  var scripts = false
  /// What gives Sosia tools for a service: programs (plan 74), and services on the web (plan 85).
  var servers: [Connector] = []
  /// The owner's home, through Home Assistant (plan 82).
  var home = HomeSetting()

  init() {}

  /// Before plan 85 one switch was for all of them.
  private enum OldKeys: CodingKey { case connectors }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    func on(_ key: CodingKeys) -> Bool { (try? container.decodeIfPresent(Bool.self, forKey: key)) ?? false }
    (useShortcuts, planner, files, scripts) = (on(.useShortcuts), on(.planner), on(.files), on(.scripts))
    servers = (try? container.decodeIfPresent([Connector].self, forKey: .servers)) ?? []
    let old = try? decoder.container(keyedBy: OldKeys.self).decodeIfPresent(Bool.self, forKey: .connectors)
    if old == false { for index in servers.indices { servers[index].isOn = false } }
    shortcuts = (try? container.decodeIfPresent([Shortcuts.Item].self, forKey: .shortcuts)) ?? []
    home = (try? container.decodeIfPresent(HomeSetting.self, forKey: .home)) ?? HomeSetting()
  }

  /// Those that the Connectors window looks after.
  var connectors: ConnectorChoices {
    get { ConnectorChoices(servers: servers, home: home) }
    set { (servers, home) = (newValue.servers, newValue.home) }
  }
  var connectorsInUse: [Connector] { connectors.connectorsInUse }

  /// The tools of the doors that are shut. They refuse, whatever the model says: but for `connector`, which can offer to
  /// connect a service.
  var shut: Set<String> {
    var tools: Set<String> = []
    if !useShortcuts || shortcuts.isEmpty { tools.insert("shortcut") }
    if !planner { tools.insert("planner") }
    if !files { tools.insert("find_files") }
    if !scripts { tools.insert("script") }
    if connectorsInUse.isEmpty { tools.insert("connector") }
    if home.inUse == nil { tools.insert("home") }
    return tools
  }

  static let tools: Set<String> = ["shortcut", "planner", "find_files", "script", "connector", "home"]

  /// In every turn's note: which are on. The model always has the tools themselves, as its list can't change while a
  /// conversation lasts, and a switch must work at once. Said once only, the model took the next turn's silence for off.
  var onLine: String? {
    let on = Self.tools.subtracting(shut).sorted()
    return on.isEmpty ? nil : "Turned on by the user now: " + on.joined(separator: ", ")
  }

  /// The names to use, once and again when they change.
  var note: String? {
    let lines = [
      useShortcuts && !shortcuts.isEmpty
        ? "The user's Shortcuts you may ask to run: " + shortcuts.map(\.name).joined(separator: " | ") : nil,
      !connectorsInUse.isEmpty
        ? "The user's connectors, for the connector tool: " + connectorsInUse.map(\.name).joined(separator: " | ")
        : nil,
    ].compactMap { $0 }
    return lines.isEmpty ? nil : lines.joined(separator: "\n")
  }
}

/// The owner's choice, shared by Settings and the tools. Read at each call, so a door shut in Settings is shut at once.
nonisolated final class DoorsSetting: Sendable {
  private let value: Mutex<Doors>
  init(_ doors: Doors = Doors()) { value = Mutex(doors) }
  var current: Doors { value.withLock { $0 } }
  func set(_ doors: Doors) { value.withLock { $0 = doors } }
}
