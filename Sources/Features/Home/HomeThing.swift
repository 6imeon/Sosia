import Brain
import Foundation

/// One thing in the owner's home, as Home Assistant has it (plan 82). Its name and state come from outside: data.
nonisolated struct HomeThing: Equatable, Sendable, Identifiable {
  /// What kind of thing it is, from what Home Assistant calls it.
  enum Kind: String, CaseIterable, Sendable {
    case light, plug, blind, door, fan, heating, hotWater = "hot_water", lock, alarm, speaker, vacuum, mower, humidifier
    case valve, siren, scene, script, sensor, camera

    /// In a list or a question.
    var word: String { self == .hotWater ? "hot water" : rawValue }
  }

  /// Home Assistant's own name for it: `light.kitchen`.
  var id: String
  var name: String
  var room: String?
  var floor: String?
  /// Who makes it known to Home Assistant: `hue`, `sonos`.
  var platform: String?
  /// The device it is part of; an Echo is several things.
  var device: String?
  var state: String
  var facts: [String: JSONValue] = [:]
  /// When its state last became what it is.
  var changed = Date.distantPast
  var degrees = "°C"

  var domain: String { String(id.prefix { $0 != "." }) }
  var isReachable: Bool { state != "unavailable" }
  /// Neither one state nor another: it says nothing about the thing.
  var isKnown: Bool { state != "unavailable" && state != "unknown" }

  private var deviceClass: String { facts["device_class"]?.string ?? "" }

  /// The kinds of thing Sosia knows. Home Assistant is asked for no others.
  static let domains = [
    "light", "switch", "input_boolean", "cover", "fan", "climate", "water_heater", "lock", "alarm_control_panel",
    "media_player", "vacuum", "lawn_mower", "humidifier", "valve", "siren", "scene", "script", "binary_sensor",
    "sensor", "camera",
    "notify", "tts",
  ]

  /// Nil: only a means for Sosia, such as a voice, or nothing the owner would name.
  var kind: Kind? {
    switch domain {
    // A Hue plug is told of as a lamp that can't be dimmed.
    case "light": platform == "hue" && facts["supported_color_modes"] == ["onoff"] ? .plug : .light
    case "switch", "input_boolean": .plug
    // Only one that says it shades: a window or something unnamed may let somebody in.
    case "cover":
      ["blind", "curtain", "shade", "shutter", "awning"].contains(deviceClass) && !soundsLikeADoor ? .blind : .door
    case "fan": .fan
    case "climate": .heating
    case "water_heater": .hotWater
    case "lock": .lock
    case "alarm_control_panel": .alarm
    case "media_player": .speaker
    case "vacuum": .vacuum
    case "lawn_mower": .mower
    case "humidifier": .humidifier
    case "valve": .valve
    case "siren": .siren
    case "scene": .scene
    case "script": .script
    case "binary_sensor", "sensor": .sensor
    case "camera": .camera
    default: nil
    }
  }

  /// Some makers call every motor a shutter, a garage's too: then its name is what tells.
  private var soundsLikeADoor: Bool {
    let words = Self.folded("\(name) \(id.replacing(".", with: " ")) \(room ?? "")")
    return ["garage", "garaj", "gate", "door", "portail", "portao", "porton", "cancello", "poort"].contains(
      where: words.contains)
      || words.split(separator: " ").contains("tor")
  }

  /// A shutter may be over a door, whatever it is called.
  var isShutter: Bool { kind == .blind && deviceClass == "shutter" }

  /// A camera whose picture can be live. The others give only stills, or the last recording.
  var isLive: Bool { kind == .camera && (facts["supported_features"]?.whole ?? 0) & Self.streams != 0 }
  /// Home Assistant's mark for a camera that can stream (`CameraEntityFeature.STREAM`).
  private static let streams = 2

  /// "Front door camera", when it is called "Front Door Live view".
  static func bare(camera name: String) -> String {
    let extra: Set<Substring> = ["camera", "cam", "cameras", "ring", "live", "view", "feed", "video", "picture"]
    return folded(name).split(separator: " ").filter { !extra.contains($0) }.joined(separator: " ")
  }

  static func isCamera(_ camera: HomeThing, called name: String) -> Bool {
    HomeOrder.hasWords(of: name, camera) || HomeOrder.hasWords(of: bare(camera: name), camera)
  }

  /// What is kept of what Home Assistant says about a thing. Of a camera only this: Ring adds an address that opens the last
  /// video for whoever has it.
  static func kept(_ facts: [String: JSONValue], of id: String) -> [String: JSONValue] {
    guard id.hasPrefix("camera.") else { return facts }
    return facts.filter { ["friendly_name", "supported_features", "access_token"].contains($0.key) }
  }

  /// The things this one stands for, when it is a group or a scene.
  var members: [String] { facts["entity_id"]?.array?.compactMap(\.string) ?? [] }

  // MARK: How it is

  func number(_ key: String) -> Double? { facts[key]?.number }

  /// How bright, open, fast or loud, 0 to 100.
  var percent: Int? {
    let share: Double? =
      switch domain {
      case "light": state == "on" ? number("brightness").map { $0 / 255 * 100 } : nil
      case "cover", "valve": number("current_position")
      case "fan": state == "on" ? number("percentage") : nil
      case "media_player": number("volume_level").map { $0 * 100 }
      case "humidifier": number("humidity")
      default: nil
      }
    // One that is on is never told as 0%.
    return share.map { max(Int($0.rounded()), $0 > 0 ? 1 : 0) }
  }

  /// What "on" and "off" mean for a sensor of that kind.
  private static let pairs: [String: (on: String, off: String)] = [
    "door": ("open", "closed"), "garage_door": ("open", "closed"), "window": ("open", "closed"),
    "opening": ("open", "closed"), "lock": ("unlocked", "locked"), "motion": ("motion", "no motion"),
    "occupancy": ("somebody there", "nobody there"), "presence": ("home", "away"), "moisture": ("wet", "dry"),
    "smoke": ("smoke", "no smoke"), "gas": ("gas", "no gas"), "carbon_monoxide": ("carbon monoxide", "clear"),
    "battery": ("battery low", "battery fine"), "battery_charging": ("charging", "not charging"),
    "running": ("running", "not running"), "plug": ("plugged in", "unplugged"), "power": ("power", "no power"),
    "connectivity": ("connected", "disconnected"), "problem": ("a problem", "fine"), "safety": ("unsafe", "safe"),
    "vibration": ("vibration", "still"), "sound": ("sound", "quiet"), "tamper": ("tampered with", "fine"),
  ]

  /// The state in words, from Home Assistant's own.
  func word(for raw: String) -> String {
    if domain == "binary_sensor", let pair = Self.pairs[deviceClass] {
      if raw == "on" { return pair.on }
      if raw == "off" { return pair.off }
    }
    return Self.plain(raw.replacing("_", with: " "))
  }

  /// How it is now: "on, 71%", "15.6 °C", "playing “Blue in Green” by Miles Davis, volume 30%".
  var words: String {
    guard isReachable else { return "not reachable" }
    guard isKnown else { return kind == .scene || kind == .script ? "ready" : "unknown" }
    var said = [word(for: state)]
    switch kind {
    case .light, .fan, .blind, .door, .valve:
      if let percent, state != "off", state != "closed" { said.append("\(percent)%") }
      if kind == .light, state == "on", facts["color_mode"]?.string == "color_temp",
        let kelvin = number("color_temp_kelvin")
      {
        said.append("\(Int(kelvin)) K")
      } else if kind == .light, state == "on", let hue = facts["hs_color"]?.array?.compactMap(\.number), hue.count == 2,
        hue[1] > 10
      {
        said.append("hue \(Int(hue[0]))°")
      }
    case .heating, .hotWater:
      if let now = number("current_temperature") { said.append("it is \(Self.tidy(now)) \(degrees)") }
      if let set = number("temperature") {
        said.append("set to \(Self.tidy(set)) \(degrees)")
      } else if let low = number("target_temp_low"), let high = number("target_temp_high") {
        said.append("set to \(Self.tidy(low)) to \(Self.tidy(high)) \(degrees)")
      }
    case .speaker:
      if let title = facts["media_title"]?.string, state == "playing" || state == "paused" {
        let artist = facts["media_artist"]?.string.map { " by \(Self.plain($0))" } ?? ""
        said[0] += " “\(Self.plain(title))”" + artist
      }
      if let percent, state != "off" {
        said.append(facts["is_volume_muted"]?.bool == true ? "muted" : "volume \(percent)%")
      }
    case .sensor where domain == "sensor":
      guard let value = Double(state) else { break }
      said = [
        [Self.tidy(value), facts["unit_of_measurement"]?.string.map(Self.plain)].compactMap { $0 }.joined(
          separator: " ")
      ]
    case .vacuum, .mower:
      if let battery = number("battery_level") { said.append("battery \(Int(battery))%") }
    default: break
    }
    return said.joined(separator: ", ")
  }

  /// Still moving to where it was told to go.
  var isOnItsWay: Bool { ["opening", "closing"].contains(state) }

  /// Whether all that can be set is the same, give or take. What it only measures or plays doesn't count: a room warms and a
  /// song ends by themselves.
  func isSet(as other: HomeThing, within slack: Int = 3) -> Bool {
    guard state == other.state else { return false }
    if let one = percent, let two = other.percent, abs(one - two) > slack { return false }
    let same = ["temperature", "target_temp_low", "target_temp_high", "is_volume_muted"]
    guard same.allSatisfy({ facts[$0] ?? .null == other.facts[$0] ?? .null }) else { return false }
    return kind != .light || state != "on" || looks(like: other)
  }

  private func looks(like other: HomeThing) -> Bool {
    let (mine, others) = (facts["color_mode"]?.string, other.facts["color_mode"]?.string)
    guard (mine == "color_temp") == (others == "color_temp") else { return false }
    if mine == "color_temp" {
      guard let one = number("color_temp_kelvin"), let two = other.number("color_temp_kelvin") else { return true }
      return abs(one - two) <= two * 0.05
    }
    guard let one = facts["hs_color"]?.array?.compactMap(\.number),
      let two = other.facts["hs_color"]?.array?.compactMap(\.number),
      one.count == 2, two.count == 2
    else { return true }
    let turn = abs(one[0] - two[0])
    // Near white the hue means nothing.
    return abs(one[1] - two[1]) <= 8 && (min(turn, 360 - turn) <= 8 || max(one[1], two[1]) <= 8)
  }

  /// Whether nobody has changed it since Sosia left it like `after`. A lamp may still have been fading, a blind still moves.
  func isUntouched(since after: HomeThing) -> Bool { isOnItsWay || isSet(as: after, within: 6) }

  static func tidy(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0...1)).grouping(.never).locale(Locale(identifier: "en_GB")))
  }

  /// One short line, with nothing in it that could end a quotation or a fence.
  static func plain(_ text: String) -> String {
    String(Notebook.oneLine(text).filter { !"<>“”|".contains($0) }.prefix(80))
  }

  // MARK: The states it can have

  /// Home Assistant's own word for a state the owner or the model named, or nil if this can't be that.
  func raw(for said: String) -> String? {
    let said = Self.folded(said)
    return states.first { Self.folded($0) == said || Self.folded(word(for: $0)) == said }
  }

  /// Every state it can have that is worth waiting for. Empty: a number, or anything at all.
  var states: [String] {
    switch domain {
    case "light", "switch", "input_boolean", "fan", "humidifier", "siren", "binary_sensor", "script": ["on", "off"]
    case "cover", "valve": ["open", "closed", "opening", "closing"]
    case "lock": ["locked", "unlocked", "jammed", "open"]
    case "media_player": ["playing", "paused", "idle", "off", "on", "standby"]
    case "vacuum": ["docked", "cleaning", "returning", "paused", "idle", "error"]
    case "lawn_mower": ["docked", "mowing", "returning", "paused", "error"]
    case "climate": facts["hvac_modes"]?.array?.compactMap(\.string) ?? []
    case "camera": ["idle", "streaming", "recording"]
    case "alarm_control_panel":
      ["disarmed", "armed_home", "armed_away", "armed_night", "arming", "pending", "triggered"]
    default: facts["options"]?.array?.compactMap(\.string) ?? []
    }
  }

  static func folded(_ text: String) -> String {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
      .replacing("_", with: " ").replacing("’", with: "'")
      .split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
}

/// The home as Home Assistant last told it: what is in it, where, and how it is.
nonisolated struct HomeState: Equatable, Sendable {
  /// What the lists of rooms, devices and things say about one thing.
  struct Place: Equatable, Sendable {
    var room: String?
    var floor: String?
    var platform: String?
    var device: String?
    /// A setting of a device, or hidden by the owner in Home Assistant.
    var isAside = false
  }

  var places: [String: Place] = [:]
  var things: [String: HomeThing] = [:]
  var degrees = "°C"

  /// From the four lists: `list_for_display`, devices, areas and floors.
  mutating func arrange(things listed: JSONValue, devices: JSONValue, areas: JSONValue, floors: JSONValue) {
    func names(_ list: JSONValue, _ key: String) -> [String: String] {
      Dictionary(
        (list.array ?? []).compactMap { one in
          guard let id = one[key]?.string, let name = one["name"]?.string else { return nil }
          return (id, HomeThing.plain(name))
        }, uniquingKeysWith: { first, _ in first })
    }
    let (rooms, storeys) = (names(areas, "area_id"), names(floors, "floor_id"))
    let floorOf = Dictionary(
      (areas.array ?? []).compactMap { area in
        area["area_id"]?.string.flatMap { id in area["floor_id"]?.string.map { (id, $0) } }
      }, uniquingKeysWith: { first, _ in first })
    let areaOf = Dictionary(
      (devices.array ?? []).compactMap { device in
        device["id"]?.string.flatMap { id in device["area_id"]?.string.map { (id, $0) } }
      }, uniquingKeysWith: { first, _ in first })
    places = Dictionary(
      (listed["entities"]?.array ?? []).compactMap { one in
        guard let id = one["ei"]?.string else { return nil }
        let device = one["di"]?.string
        let area = one["ai"]?.string ?? device.flatMap { areaOf[$0] }
        return (
          id,
          Place(
            room: area.flatMap { rooms[$0] }, floor: area.flatMap { floorOf[$0] }.flatMap { storeys[$0] },
            platform: one["pl"]?.string, device: device, isAside: one["ec"] != nil || one["hb"]?.bool == true)
        )
      }, uniquingKeysWith: { first, _ in first })
    for id in things.keys { place(id) }
  }

  private mutating func place(_ id: String) {
    let place = places[id]
    things[id]?.room = place?.room
    things[id]?.floor = place?.floor
    things[id]?.platform = place?.platform
    things[id]?.device = place?.device
    things[id]?.degrees = degrees
  }

  /// One message of `subscribe_entities`: `a` all of a thing, `c` what changed, `r` those gone. The first after a break has
  /// everything: what isn't in it went meanwhile.
  mutating func take(_ event: JSONValue, isFirst: Bool = false) {
    if isFirst { things = things.filter { event["a"]?[$0.key] != nil } }
    for (id, all) in event["a"]?.object ?? [:] {
      guard HomeThing.domains.contains(String(id.prefix { $0 != "." })) else { continue }
      let facts = HomeThing.kept(all["a"]?.object ?? [:], of: id)
      things[id] = HomeThing(
        id: id, name: HomeThing.plain(facts["friendly_name"]?.string ?? id), state: all["s"]?.string ?? "unknown",
        facts: facts, changed: Self.time(all) ?? .distantPast)
      place(id)
    }
    for (id, change) in event["c"]?.object ?? [:] where things[id] != nil {
      let (more, less) = (change["+"], change["-"])
      for (key, value) in HomeThing.kept(more?["a"]?.object ?? [:], of: id) { things[id]?.facts[key] = value }
      for key in less?["a"]?.array?.compactMap(\.string) ?? [] { things[id]?.facts[key] = nil }
      if let name = more?["a"]?["friendly_name"]?.string { things[id]?.name = HomeThing.plain(name) }
      if let state = more?["s"]?.string { things[id]?.state = state }
      if let time = more.flatMap(Self.time) { things[id]?.changed = time }
    }
    for id in event["r"]?.array?.compactMap(\.string) ?? [] { things[id] = nil }
  }

  /// When the state last changed; when it isn't given, that was also the last update.
  private static func time(_ state: JSONValue) -> Date? {
    state["lc"]?.number.map { Date(timeIntervalSince1970: $0) }
  }

  /// What the owner could name, in order: not the settings of devices, nor what the owner left out.
  func shown(without left: Set<String> = []) -> [HomeThing] {
    things.values.filter { $0.kind != nil && !left.contains($0.id) && places[$0.id]?.isAside != true }
      .sorted { ($0.room ?? "\u{10FFFF}", $0.name, $0.id) < ($1.room ?? "\u{10FFFF}", $1.name, $1.id) }
  }
}
