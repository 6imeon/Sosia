import Brain
import Foundation

/// The owner's choices for the home, in Connectors (plan 82).
nonisolated struct HomeSetting: Codable, Equatable, Sendable {
  struct Item: Codable, Equatable, Hashable, Sendable, Identifiable {
    var id: String
    var name: String
  }

  var isOn = false
  var account: HomeAccount?
  /// Plugs, scenes, scripts and shutters the owner lets through without a question.
  var free: [Item] = []
  /// What Sosia never looks at or touches.
  var leftOut: [Item] = []

  init() {}

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    isOn = (try? container.decodeIfPresent(Bool.self, forKey: .isOn)) ?? false
    account = (try? container.decodeIfPresent(HomeAccount.self, forKey: .account)) ?? nil
    free = (try? container.decodeIfPresent([Item].self, forKey: .free)) ?? []
    leftOut = (try? container.decodeIfPresent([Item].self, forKey: .leftOut)) ?? []
  }

  /// The home to talk to, when it is on and signed in.
  var inUse: HomeAccount? { isOn ? account : nil }
  var freeIDs: Set<String> { Set(free.map(\.id)) }
  var leftOutIDs: Set<String> { Set(leftOut.map(\.id)) }

  /// Only these may be let through: a lock, a door or a siren never is.
  static func mayBeFree(_ thing: HomeThing) -> Bool {
    [.plug, .scene, .script].contains(thing.kind) || thing.isShutter
  }
}

/// Why an order can't be, in words for the model.
nonisolated struct HomeRefusal: Error, Equatable {
  var words: String
  init(_ words: String) { self.words = words }
}

/// What the owner wants of some things: the same whatever makes them (plan 82). Pure, so it is tested.
nonisolated struct HomeOrder: Equatable, Sendable {
  enum To: String, CaseIterable, Sendable {
    case on, off, open, close, stop, lock, unlock, run, play, pause, next, previous, mute, unmute, dock, group, ungroup
  }

  var to: To?
  /// Brightness, how far open, how fast, how loud.
  var percent: Int?
  /// More or less of that, or of the temperature.
  var by: Double?
  var colour: String?
  var warmth: Int?
  var temperature: Double?
  /// Who else plays the same, for `group`: their ids.
  var with: [String] = []
  /// What is to play, by name.
  var music: String?

  var isEmpty: Bool {
    to == nil && percent == nil && by == nil && colour == nil && warmth == nil && temperature == nil
  }

  // MARK: Which things

  /// The things the names mean, or all of some kinds in a room. One name is one thing, or it is asked which.
  static func choose(
    _ names: [String], room: String?, kinds: Set<HomeThing.Kind>, from all: [HomeThing],
    can: (HomeThing) -> Bool = { _ in true }, prefer: (HomeThing) -> Bool = { _ in true }
  ) throws(HomeRefusal) -> [HomeThing] {
    var near = all
    if let room, !isEverywhere(room) {
      near = all.filter { isIn($0, room) }
      guard !near.isEmpty else {
        let rooms = Set(all.compactMap(\.room)).union(all.compactMap(\.floor)).sorted()
        throw HomeRefusal("not_found: there is no room called \(room). Rooms: \(rooms.joined(separator: ", "))")
      }
    }
    if !kinds.isEmpty { near = near.filter { $0.kind.map(kinds.contains) == true } }
    guard !names.isEmpty else {
      guard room != nil, !kinds.isEmpty else {
        throw HomeRefusal("bad_args: give names, or room and kinds together (room: all for the whole home)")
      }
      let able = near.filter(can)
      guard !able.isEmpty else {
        throw near.contains { !$0.isReachable }
          ? HomeRefusal("unavailable: Home Assistant can't reach any of them now")
          : HomeRefusal("not_found: there is nothing like that there")
      }
      // Two that are one speaker, known in two ways.
      let better = able.filter(prefer)
      return able.filter { thing in prefer(thing) || !better.contains { isTwin($0, thing) } }
    }
    var chosen: [HomeThing] = []
    for name in names {
      var found = named(name, in: near)
      // Two of a name, such as a lamp and a speaker both called Kitchen: only one may take the order.
      if found.count > 1 {
        let able = found.filter(can)
        if !able.isEmpty { found = able }
        if found.filter(prefer).count == 1 { found = found.filter(prefer) }
      }
      guard let first = found.first else {
        throw HomeRefusal(
          "not_found: nothing is called \(name)\(near.count < all.count ? " there" : ""); look for its name")
      }
      guard found.count == 1 else {
        let list = found.prefix(8).map { "\($0.name) (\(place($0)))" }.joined(separator: ", ")
        throw HomeRefusal("which: \(found.count) are like \(name): \(list). Use the whole name, with room or kinds")
      }
      if !chosen.contains(where: { $0.id == first.id }) { chosen.append(first) }
    }
    return chosen
  }

  /// Whether two are one speaker, known in two ways: one name, and not in two rooms.
  static func isTwin(_ one: HomeThing, _ other: HomeThing) -> Bool {
    one.id != other.id && HomeThing.folded(one.name) == HomeThing.folded(other.name)
      && (one.room == other.room || one.room == nil || other.room == nil)
  }

  /// Those an order for all of a kind can't reach, which would otherwise not be told.
  static func outOfReach(room: String?, kinds: Set<HomeThing.Kind>, from all: [HomeThing]) -> [HomeThing] {
    all.filter { thing in
      !thing.isReachable && thing.kind.map(kinds.contains) == true
        && (room.map { isEverywhere($0) || isIn(thing, $0) } ?? false)
    }
  }

  static func isEverywhere(_ room: String) -> Bool {
    ["all", "everywhere", "home", "house"].contains(HomeThing.folded(room))
  }

  static func isIn(_ thing: HomeThing, _ room: String) -> Bool {
    let room = HomeThing.folded(room)
    return [thing.room, thing.floor].compactMap { $0 }.map(HomeThing.folded).contains(room)
  }

  /// The whole name first, then with its room said, then one that has all the words.
  private static func named(_ name: String, in all: [HomeThing]) -> [HomeThing] {
    let said = HomeThing.folded(name)
    guard !said.isEmpty else { return [] }
    let whole = all.filter { $0.id == name || HomeThing.folded($0.name) == said }
    if !whole.isEmpty { return whole }
    let words = words(of: name)
    guard !words.isEmpty else { return [] }
    let inRoom = all.filter { thing in
      Set(HomeThing.folded("\(thing.room ?? "") \(thing.name)").split(separator: " ")) == words
    }
    if !inRoom.isEmpty { return inRoom }
    return all.filter { hasWords(of: name, $0) }
  }

  private static func words(of name: String) -> Set<Substring> {
    Set(HomeThing.folded(name).split(separator: " ")).subtracting(["the", "my"])
  }

  /// Whether all the words of a name are in the thing's own, its room's and its floor's.
  static func hasWords(of name: String, _ thing: HomeThing) -> Bool {
    let words = words(of: name)
    let whole = HomeThing.folded([thing.room, thing.floor, thing.name].compactMap { $0 }.joined(separator: " "))
    return !words.isEmpty && words.isSubset(of: whole.split(separator: " "))
  }

  /// "light, Kitchen".
  static func place(_ thing: HomeThing) -> String {
    [thing.kind?.word, thing.room].compactMap { $0 }.joined(separator: ", ")
  }

  // MARK: What to send

  /// Whether a thing of that kind can take the order at all.
  func suits(_ thing: HomeThing) -> Bool { (try? call(for: thing)) != nil }

  /// The calls for all of them, those alike in one.
  func calls(for things: [HomeThing]) throws(HomeRefusal) -> [HomeCall] {
    var calls: [HomeCall] = []
    for thing in things {
      for new in try call(for: thing) {
        if let index = calls.firstIndex(where: {
          $0.domain == new.domain && $0.service == new.service && $0.data == new.data
        }) {
          calls[index].ids += new.ids
        } else {
          calls.append(new)
        }
      }
    }
    return calls
  }

  private func call(for thing: HomeThing) throws(HomeRefusal) -> [HomeCall] {
    guard thing.isReachable else { throw HomeRefusal("unavailable: Home Assistant can't reach \(thing.name)") }
    func one(_ service: String, _ data: [String: JSONValue] = [:]) -> [HomeCall] {
      [HomeCall(domain: thing.domain, service: service, ids: [thing.id], data: data)]
    }
    let no = HomeRefusal("bad_args: \(thing.name) is a \(thing.kind?.word ?? "thing") and can't do that")
    let level = try level(for: thing)
    switch thing.kind {
    case .light:
      guard to == nil || to == .on || to == .off, temperature == nil else { throw no }
      if to == .off || level == 0 { return one("turn_off") }
      return one("turn_on", try light(thing, level))
    case .plug, .siren:
      guard isPlain, to == .on || to == .off else { throw no }
      return one(to == .on ? "turn_on" : "turn_off")
    case .blind, .door:
      guard hasNoLook, temperature == nil else { throw no }
      if let level { return one("set_cover_position", ["position": .number(Double(level))]) }
      switch to {
      case .open: return one("open_cover")
      case .close: return one("close_cover")
      case .stop: return one("stop_cover")
      default: throw no
      }
    case .valve:
      guard isPlain else { throw no }
      switch to {
      case .open: return one("open_valve")
      case .close: return one("close_valve")
      case .stop: return one("stop_valve")
      default: throw no
      }
    case .fan:
      guard hasNoLook, temperature == nil else { throw no }
      if to == .off || level == 0 { return one("turn_off") }
      if let level { return one("set_percentage", ["percentage": .number(Double(level))]) }
      guard to == .on else { throw no }
      return one("turn_on")
    case .heating, .hotWater:
      guard hasNoLook, percent == nil else { throw no }
      if let degrees = degrees(for: thing) {
        guard to == nil || to == .on else { throw no }
        return one("set_temperature", ["temperature": .number(degrees)])
      }
      guard by == nil else {
        throw HomeRefusal("unavailable: \(thing.name) has no one temperature set; give temperature")
      }
      guard to == .on || to == .off else { throw no }
      return one(to == .on ? "turn_on" : "turn_off")
    case .lock:
      guard isPlain, to == .lock || to == .unlock else { throw no }
      return one(to == .lock ? "lock" : "unlock")
    case .speaker: return try speaker(thing, level, one, no)
    case .vacuum:
      guard isPlain else { throw no }
      switch to {
      case .on, .run: return one("start")
      case .pause: return one("pause")
      case .stop: return one("stop")
      case .dock, .off: return one("return_to_base")
      default: throw no
      }
    case .mower:
      guard isPlain else { throw no }
      switch to {
      case .on, .run: return one("start_mowing")
      case .pause, .stop: return one("pause")
      case .dock, .off: return one("dock")
      default: throw no
      }
    case .humidifier:
      guard hasNoLook, temperature == nil else { throw no }
      if to == .off { return one("turn_off") }
      if let level { return one("set_humidity", ["humidity": .number(Double(level))]) }
      guard to == .on else { throw no }
      return one("turn_on")
    case .scene, .script:
      guard isPlain, to == .run || to == .on else { throw no }
      return one("turn_on")
    case .alarm:
      throw HomeRefusal("refused: Sosia only reads an alarm; the user sets it themselves")
    case .camera: throw HomeRefusal("bad_args: \(thing.name) is a camera: use show")
    case .sensor, nil: throw HomeRefusal("bad_args: \(thing.name) can only be read")
    }
  }

  private var hasNoLook: Bool { colour == nil && warmth == nil }
  private var isPlain: Bool { hasNoLook && percent == nil && by == nil && temperature == nil }

  /// The percentage it is to have, from `percent`, or `by` and how it is now.
  private func level(for thing: HomeThing) throws(HomeRefusal) -> Int? {
    if let percent { return percent }
    guard let by, thing.kind != .heating, thing.kind != .hotWater else { return nil }
    let now: Int
    if let known = thing.percent {
      now = known
    } else if thing.kind == .light || thing.kind == .fan {
      now = thing.state == "off" ? 0 : 100
    } else {
      throw HomeRefusal("unavailable: \(thing.name) doesn't say how it is now; give percent")
    }
    let new = min(max(now + Int(by.rounded()), 0), 100)
    // Dimmed, not put out: "off" is said.
    return thing.kind == .light && now > 0 ? max(new, 1) : new
  }

  /// The temperature it is to have.
  func degrees(for thing: HomeThing) -> Double? {
    temperature ?? by.flatMap { by in thing.number("temperature").map { $0 + by } }
  }

  private func light(_ thing: HomeThing, _ level: Int?) throws(HomeRefusal) -> [String: JSONValue] {
    var data: [String: JSONValue] = [:]
    let modes = Set(thing.facts["supported_color_modes"]?.array?.compactMap(\.string) ?? [])
    if let level {
      guard modes != ["onoff"] else { throw HomeRefusal("unavailable: \(thing.name) can't be dimmed") }
      data["brightness_pct"] = .number(Double(level))
    }
    if let warmth {
      guard modes.contains("color_temp") || !modes.isDisjoint(with: Self.colourModes) else {
        throw HomeRefusal("unavailable: \(thing.name) can't change how warm it is")
      }
      data["color_temp_kelvin"] = .number(Double(warmth))
    } else if let colour {
      guard !modes.isDisjoint(with: Self.colourModes) else {
        throw HomeRefusal("unavailable: \(thing.name) has no colours")
      }
      if let hex = colour.wholeMatch(of: /#([0-9A-Fa-f]{6})/), let value = Int(hex.1, radix: 16) {
        data["rgb_color"] = .array([value >> 16, value >> 8 & 255, value & 255].map { .number(Double($0)) })
      } else if colour.wholeMatch(of: /[A-Za-z ]{3,30}/) != nil {
        data["color_name"] = .string(colour.lowercased().replacing(" ", with: ""))
      } else {
        throw HomeRefusal("bad_args: colour is a CSS colour name, or #RRGGBB")
      }
    }
    return data
  }

  private static let colourModes: Set<String> = ["hs", "rgb", "rgbw", "rgbww", "xy"]

  private func speaker(
    _ thing: HomeThing, _ level: Int?, _ one: (String, [String: JSONValue]) -> [HomeCall], _ no: HomeRefusal
  ) throws(HomeRefusal) -> [HomeCall] {
    guard hasNoLook, temperature == nil else { throw no }
    var calls: [HomeCall] = []
    if let level { calls += one("volume_set", ["volume_level": .number(Double(level) / 100)]) }
    switch to {
    case nil: break
    case .play: calls += one("media_play", [:])
    case .pause: calls += one("media_pause", [:])
    case .stop: calls += one("media_stop", [:])
    case .next: calls += one("media_next_track", [:])
    case .previous: calls += one("media_previous_track", [:])
    case .mute, .unmute: calls += one("volume_mute", ["is_volume_muted": .bool(to == .mute)])
    case .on: calls += one("turn_on", [:])
    case .off: calls += one("turn_off", [:])
    case .group:
      let others = with.filter { $0 != thing.id }
      guard !others.isEmpty else { throw HomeRefusal("bad_args: group needs with: the speakers to join it") }
      calls += one("join", ["group_members": .array(others.map { .string($0) })])
    case .ungroup: calls += one("unjoin", [:])
    default: throw no
    }
    guard !calls.isEmpty else { throw no }
    return calls
  }

  // MARK: What asks first

  /// Kinds that go at once when the owner asks: each can be put back, and none lets anybody in.
  static let easy: Set<HomeThing.Kind> = [.light, .blind, .fan, .speaker, .vacuum, .humidifier, .heating]
  static let loud = 60

  /// Why this one waits for Return or a click, or nil when it needn't. Sosia's own rule: nothing that Home Assistant or
  /// the model says loosens it.
  func why(_ thing: HomeThing, free: Set<String>, leftOut: Set<String> = [], home: [String: HomeThing]) -> String? {
    guard let kind = thing.kind else { return "Sosia doesn't know what it is" }
    // Before what is let through: that was said of the scene, this of the thing in it.
    if let member = thing.members.first(where: leftOut.contains) {
      return "it also changes \(home[member]?.name ?? "something"), which you left out"
    }
    if HomeSetting.mayBeFree(thing), free.contains(thing.id) { return nil }
    // A group is as strict as the strictest thing in it. One in itself is no group.
    if kind != .scene, kind != .script, !thing.members.isEmpty {
      for member in thing.members where member != thing.id {
        guard let one = home[member] else { return "Sosia can't tell all that it changes" }
        // A group in a group isn't followed for ever.
        guard one.members.isEmpty || one.members == [one.id] else { return "Sosia can't tell all that it changes" }
        var alone = one
        alone.facts["entity_id"] = nil
        if let why = why(alone, free: free, leftOut: leftOut, home: home) { return why }
      }
    }
    if thing.facts["is_hue_group"]?.bool == true, !Self.isLampsOnly(home, leftOut) {
      return "Sosia can't tell all that it changes"
    }
    switch kind {
    case .scene:
      return Self.isEasy(scene: thing, leftOut: leftOut, home) ? nil : "Sosia can't tell all that it changes"
    case .script: return "a script can do anything"
    case .plug: return "Sosia can't tell what is plugged in"
    case .lock, .door: return "it can let somebody in"
    case .valve, .hotWater: return "it is water"
    case .siren: return "it is loud"
    case .mower: return "it has blades"
    case .alarm, .sensor, .camera: return "it can only be read"
    case .heating:
      if to == .off { return nil }
      // Turned on, it heats to what it was set to before: a sauna too.
      guard let degrees = degrees(for: thing) ?? thing.number("target_temp_high") ?? thing.number("temperature") else {
        return "it doesn't say how warm it would get"
      }
      let ordinary = thing.degrees.contains("F") ? 50.0...77.0 : 10.0...25.0
      return ordinary.contains(degrees) ? nil : "\(HomeThing.tidy(degrees)) \(thing.degrees) is out of the ordinary"
    case .speaker:
      guard let level = try? level(for: thing), level > Self.loud, level > thing.percent ?? 0 else { return nil }
      return "\(level)% is loud"
    case .blind: return thing.isShutter && opens(thing) ? "a shutter may let somebody in" : nil
    default: return Self.easy.contains(kind) ? nil : "Sosia doesn't know what it is"
    }
  }

  /// A scene made only of lamps and the like: the bridge's own, or one that says what is in it.
  static func isEasy(scene: HomeThing, leftOut: Set<String>, _ home: [String: HomeThing]) -> Bool {
    if scene.platform == "hue" { return isLampsOnly(home, leftOut) }
    guard !scene.members.isEmpty else { return false }
    // How warm or how loud it would be, it doesn't say.
    return scene.members.allSatisfy { id in
      home[id].map { [.light, .blind, .fan, .vacuum, .humidifier].contains($0.kind) && !$0.isShutter } == true
    }
  }

  /// A Hue scene or room doesn't say what is in it: lamps only, unless a plug or something left out hangs on the bridge.
  private static func isLampsOnly(_ home: [String: HomeThing], _ leftOut: Set<String>) -> Bool {
    !home.values.contains { $0.platform == "hue" && ($0.kind == .plug || leftOut.contains($0.id)) }
  }

  /// Whether it would be more open than now.
  private func opens(_ thing: HomeThing) -> Bool {
    if to == .open { return true }
    guard let level = try? level(for: thing) else { return false }
    return level > (thing.percent ?? 0)
  }

  // MARK: How it is said, and whether it is so

  /// "Unlock", "Set to 30%", for the question and the record.
  var words: String {
    var said: [String] = music.map { ["Play “\(HomeThing.plain($0))”"] } ?? []
    switch to {
    case .play where music != nil: break
    case .on: if percent == nil, by == nil, colour == nil, warmth == nil, temperature == nil { said.append("Turn on") }
    case .off: said.append("Turn off")
    case .dock: said.append("Send home")
    case .group: said.append("Group")
    case let to?: said.append(to.rawValue.prefix(1).uppercased() + to.rawValue.dropFirst())
    case nil: break
    }
    if let percent { said.append("Set to \(percent)%") }
    if let by { said.append("\(by < 0 ? "Lower" : "Raise") by \(HomeThing.tidy(abs(by)))") }
    if let temperature { said.append("Set to \(HomeThing.tidy(temperature))°") }
    if let colour { said.append("Make it \(HomeThing.plain(colour))") }
    if let warmth { said.append("Set to \(warmth) K") }
    return said.joined(separator: ", ")
  }

  /// Whether the thing is now as it was asked to be, in every part. Nil: nothing it says can tell.
  func isDone(_ now: HomeThing, before: HomeThing) -> Bool? {
    guard now.isKnown else { return now.kind == .scene || now.kind == .script ? nil : false }
    if [.scene, .script].contains(now.kind) { return nil }
    let level = try? level(for: before)
    if level == 0, now.state == "off" || now.state == "closed" { return true }
    var parts: [Bool?] = []
    if let degrees = degrees(for: before), [.heating, .hotWater].contains(now.kind) {
      parts.append(now.number("temperature").map { abs($0 - degrees) < 0.6 } ?? false)
    } else if let level, to != .off {
      parts.append(now.percent.map { abs($0 - level) <= 3 || now.isOnItsWay } ?? false)
    }
    if !hasNoLook, now.kind == .light { parts.append(hasLook(now)) }
    if let music { parts.append(plays(music, now, before)) } else if let to { parts.append(isDone(to, now)) }
    if parts.contains(false) { return false }
    return parts.isEmpty || parts.contains(nil) ? nil : true
  }

  private func isDone(_ to: To, _ now: HomeThing) -> Bool? {
    switch to {
    case .on: now.state != "off" && (now.kind != .vacuum || now.state == "cleaning")
    case .off: ["off", "standby", "docked", "returning"].contains(now.state)
    // One half open is open too: only the whole way, or on it, will do.
    case .open: now.state == "opening" || (now.state == "open" && now.percent.map { $0 >= 97 } != false)
    case .close: ["closed", "closing"].contains(now.state)
    case .lock: ["locked", "locking"].contains(now.state)
    case .unlock: ["unlocked", "unlocking", "open"].contains(now.state)
    case .play: ["playing", "buffering"].contains(now.state)
    case .pause: ["paused", "idle"].contains(now.state)
    case .run: ["cleaning", "mowing"].contains(now.state)
    case .dock: ["docked", "returning"].contains(now.state)
    case .mute, .unmute: now.facts["is_volume_muted"]?.bool == (to == .mute)
    case .group:
      now.facts["group_members"]?.array.flatMap { all in
        all.isEmpty ? nil : Set(all.compactMap(\.string)).isSuperset(of: with)
      }
    case .stop, .next, .previous, .ungroup: nil
    }
  }

  /// A lamp shows a colour as near as it can: that it took one, or a white near the one asked for, is enough.
  private func hasLook(_ now: HomeThing) -> Bool {
    guard now.state == "on" else { return false }
    let isWhite = now.facts["color_mode"]?.string == "color_temp"
    if let warmth, isWhite { return now.number("color_temp_kelvin").map { abs($0 - Double(warmth)) < 400 } ?? true }
    return !isWhite || warmth != nil
  }

  /// Playing, and not still what it played before.
  private func plays(_ music: String, _ now: HomeThing, _ before: HomeThing) -> Bool {
    guard isDone(.play, now) == true else { return false }
    let told = ["media_title", "media_artist", "media_album_name", "media_playlist", "media_content_id", "source"]
    if before.state != "playing" || told.contains(where: { now.facts[$0] != before.facts[$0] }) { return true }
    let said = HomeThing.folded(music)
    return told.contains { now.facts[$0]?.string.map { HomeThing.folded($0).contains(said) } == true }
  }

  // MARK: Putting it back

  /// Kinds whose whole state Home Assistant can be asked to bring back. Never what always asks.
  static let restorable: Set<HomeThing.Kind> = [.light, .blind, .fan, .heating, .humidifier, .speaker]

  private static let kept = [
    "brightness", "color_mode", "color_temp_kelvin", "hs_color", "rgb_color", "rgbw_color", "rgbww_color", "xy_color",
    "effect", "current_position", "current_tilt_position", "percentage", "oscillating", "direction", "preset_mode",
    "temperature", "target_temp_high", "target_temp_low", "fan_mode", "humidity", "volume_level", "is_volume_muted",
  ]

  /// Whether its state before is all there is to put back. What played, and who played along, isn't in it.
  var isUndoable: Bool { music == nil && ![.next, .previous, .group, .ungroup, .stop].contains(to) }

  /// The thing as this order leaves it: a blind still on its way is there in a while.
  func landed(_ now: HomeThing, before: HomeThing) -> HomeThing {
    guard now.isOnItsWay else { return now }
    guard let end = (try? level(for: before)) ?? (to == .open ? 100 : to == .close ? 0 : nil) else { return now }
    var there = now
    there.state = end > 0 ? "open" : "closed"
    if now.percent != nil { there.facts["current_position"] = .number(Double(end)) }
    return there
  }

  /// The call that makes a thing as it was.
  static func putBack(_ before: HomeThing) -> HomeCall? {
    guard let kind = before.kind, restorable.contains(kind), before.isKnown else { return nil }
    var state: [String: JSONValue] = ["state": .string(before.state)]
    for key in kept { if let value = before.facts[key], value != .null { state[key] = value } }
    return HomeCall(domain: "scene", service: "apply", data: ["entities": [before.id: .object(state)]])
  }
}
