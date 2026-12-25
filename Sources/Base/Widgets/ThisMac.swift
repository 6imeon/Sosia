import Darwin
import Foundation
import IOKit.ps

/// How the Mac is doing (plan 59). Read here, and shown here: the model hears no app's name.
struct ThisMac: Sendable, Equatable {
  /// 0 to 100. Nil on a Mac with no battery.
  var battery: Int?
  var isPluggedIn = false
  var free: Int64?
  var awake: TimeInterval
  /// The apps using the most memory, in bytes.
  var apps: [(name: String, bytes: UInt64)] = []

  static func == (one: ThisMac, other: ThisMac) -> Bool {
    one.battery == other.battery && one.isPluggedIn == other.isPluggedIn && one.free == other.free
      && one.awake == other.awake && one.apps.map(\.name) == other.apps.map(\.name)
      && one.apps.map(\.bytes) == other.apps.map(\.bytes)
  }

  static func read() -> ThisMac {
    var mac = ThisMac(awake: ProcessInfo.processInfo.systemUptime)
    if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
      let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
    {
      for source in list {
        guard let facts = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
          facts[kIOPSTypeKey] as? String == kIOPSInternalBatteryType, let now = facts[kIOPSCurrentCapacityKey] as? Int,
          let most = facts[kIOPSMaxCapacityKey] as? Int, most > 0
        else { continue }
        mac.battery = now * 100 / most
        mac.isPluggedIn = facts[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
      }
    }
    mac.free = try? URL(filePath: NSHomeDirectory()).resourceValues(forKeys: [
      .volumeAvailableCapacityForImportantUsageKey
    ])
    .volumeAvailableCapacityForImportantUsage
    mac.apps = busiest()
    return mac
  }

  /// Every process of the owner's, added up by the app it is part of.
  private static func busiest() -> [(name: String, bytes: UInt64)] {
    var pids = [pid_t](repeating: 0, count: Int(max(0, proc_listallpids(nil, 0))) + 64)
    let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
    var apps: [String: UInt64] = [:]
    var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    for pid in pids.prefix(Int(max(0, count))) where pid > 0 {
      let length = proc_pidpath(pid, &path, UInt32(path.count))
      guard length > 0,
        let app = app(String(decoding: path.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self))
      else { continue }
      var usage = rusage_info_v4()
      let read = withUnsafeMutablePointer(to: &usage) { usage in
        usage.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
      }
      if read == 0 { apps[app, default: 0] += usage.ri_phys_footprint }
    }
    return apps.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(3).map { ($0.key, $0.value) }
  }

  /// "/Applications/Chrome.app/…/Helper.app/…" is part of Chrome.
  static func app(_ path: String) -> String? {
    path.split(separator: "/").first { $0.hasSuffix(".app") }.map { plain(String($0.dropLast(4)), limit: 30) }
  }

  var card: WidgetCard {
    var facts: [WidgetCard.Fact] = []
    if let battery { facts.append(.init(isPluggedIn ? "Plugged in" : "Battery", "\(battery)%")) }
    if let free { facts.append(.init("Free space", Self.space(free))) }
    facts.append(.init("Awake for", Self.time(awake)))
    var card = WidgetCard("This Mac", blocks: [.facts(facts)])
    card.subject = .mac
    if apps.count > 1 {
      card.blocks.append(.words("Using the most memory"))
      card.blocks.append(
        .bars(
          apps.map { app in
            let gigabytes = Double(app.bytes) / 1_073_741_824
            return .init(app.name, gigabytes, words: gigabytes.formatted(Self.oneDigit) + " GB")
          }))
    }
    card.spoken =
      [
        battery.map { "The battery is at \($0) per cent" }, free.map { "\(Self.space($0)) free" },
      ].compactMap { $0 }.joined(separator: ", with ").capitalisedFirst + "."
    card.summary =
      "how the Mac is: " + facts.map { "\($0.name.lowercased()) \($0.value)" }.joined(separator: ", ")
      + ". The apps using the most memory are on the card only"
    return card
  }

  private static let oneDigit = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1))
    .locale(Locale(identifier: "en_GB"))

  /// As Finder counts: a gigabyte is a thousand million bytes.
  static func space(_ bytes: Int64) -> String {
    let gigabytes = Double(bytes) / 1e9
    return gigabytes >= 1000 ? (gigabytes / 1000).formatted(oneDigit) + " TB" : "\(Int(gigabytes)) GB"
  }

  static func time(_ awake: TimeInterval) -> String {
    let hours = Int(awake / 3600)
    if hours < 1 { return "\(max(1, Int(awake / 60))) min" }
    return hours < 48 ? (hours == 1 ? "1 hour" : "\(hours) hours") : "\(hours / 24) days"
  }
}
