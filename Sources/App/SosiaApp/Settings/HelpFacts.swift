import Brain
import Foundation
import Safety
import WidgetFacts

/// What the handbook needs to know of how Sosia is now (plan 95).
nonisolated struct HelpFacts {
  var settings: SosiaSettings
  /// The wake shortcut, or nil when none works.
  var wake: KeyCombo?
  /// The shortcuts that didn't register, by `HotKeyCenter.ID`.
  var failedKeys: Set<UInt32> = []
  var permissions: [PermissionKind: PermissionState] = [:]
  /// The model chosen, by its name and its connection's.
  var model = ""
  var connection = ""
  /// The model was changed while Sosia is awake, so another still answers.
  var isModelForNextWake = false
  /// How it is until Sosia sleeps, which the owner's words may have changed from the setting.
  var pace = Pace.steady
  var isOnOneScreen = false
  var replies = ReplyMode.spoken
  var hasLearntVoice = false
  var login = LoginItemState.off
  /// What hearing and the voice still need.
  var speech = SpeechSetup.Stage.ready
  var isAtHome = true
  /// How full the plan's limits are, in words.
  var usage: [String] = []
  /// The coding apps whose notices are added, by name.
  var notices: [String] = []
  var hearsWaits = false
  var guides = 0
  var version = ""

  var now: HelpNow {
    HelpNow(
      version: version,
      states: Dictionary(
        uniqueKeysWithValues: HelpTopic.allCases.compactMap { topic in state(topic).map { (topic, $0) } }),
      problems: problems, isReady: missing.isEmpty && speechNeeds == nil, blocked: blocked)
  }

  private var blocked: [HelpTopic: String] {
    let needs: [(HelpTopic, PermissionKind)] = [(.explain, .screenRecording), (.operate, .accessibility)]
    var all = needs.reduce(into: [HelpTopic: String]()) { all, need in
      if missing.contains(need.1) { all[need.0] = need.1.title }
    }
    if failedKeys.contains(HotKeyCenter.ID.type) { all[.typing] = "its shortcut" }
    return all
  }

  private var problems: [String] {
    var all = missing.map { "\($0.title) isn't allowed" }
    if wake == nil { all.append("the wake shortcut is \(Self.wakeTaken)") }
    if failedKeys.contains(HotKeyCenter.ID.mute) { all.append("the mute shortcut \(Self.keyFailed)") }
    if failedKeys.contains(HotKeyCenter.ID.type) { all.append("the shortcut to type \(Self.keyFailed)") }
    if failedKeys.contains(HotKeyCenter.ID.hold) { all.append("the hold-to-talk shortcut \(Self.keyFailed)") }
    if let setup { all.append(setup) }
    return all
  }

  private static let wakeTaken = "taken by the system: use the menu bar"
  private static let keyFailed = "didn't work; another app may use it"
  private static let turnedOnByAsking = "off; just ask for it, and Return turns it on"

  private var speechNeeds: String? {
    switch speech {
    case .needed: "hearing and the voice are still to be downloaded"
    case .fetching: "hearing and the voice are being downloaded"
    case .checking, .ready: nil
    }
  }

  /// What is left of getting Sosia ready.
  private var setup: String? {
    let left = [speechNeeds, isAtHome ? nil : "Sosia isn't in the Applications folder"].compactMap(\.self)
    return left.isEmpty ? nil : left.joined(separator: ", and ")
  }

  private func key(_ combo: KeyCombo, _ id: UInt32) -> String {
    failedKeys.contains(id) ? "\(combo.display) (\(Self.keyFailed))" : combo.display
  }

  private var missing: [PermissionKind] {
    PermissionKind.allCases.filter { permissions[$0].map { $0 != .granted } ?? false }
  }

  private func onOff(_ isOn: Bool) -> String { isOn ? "on" : "off" }

  /// Nil: there is nothing about it that can be one way or another. No default: a new topic must say which it is.
  private func state(_ topic: HelpTopic) -> String? {
    let doors = settings.doors
    if topic == .news {
      let names = settings.news.inUse.map(\.told)
      return names.isEmpty ? "off: no paper is turned on" : "on: " + names.joined(separator: ", ")
    }
    if let kind = topic.widget { return onOff(settings.widgets.isOn(kind)) }
    switch topic {
    case .weather, .news, .money, .trip, .flight, .fares, .location, .written, .timer, .list, .time, .mac, .day:
      return nil
    case .stop, .explain, .operate, .point, .teach, .diagrams, .pictures, .undo, .tabs, .music, .backgroundTasks,
      .agentSessions, .inOtherWords, .review, .presenting, .privacy, .codingAgents:
      return nil
    case .version: return version
    case .cardSize: return settings.cardSize.words
    case .setup: return setup ?? "all done"
    case .wake:
      return wake.map { "the shortcut is \($0.display)" } ?? "the shortcut is \(Self.wakeTaken)"
    case .mute: return "the shortcut is \(mute)"
    case .typing: return "\(type) to type, hold \(hold) to talk"
    case .hotkeys:
      return [
        wake.map { "wake or sleep \($0.display)" }, "mute \(mute)", "type \(type)",
        "hold to talk \(hold)", "stop: Esc twice",
      ].compactMap(\.self).joined(separator: ", ")
    case .name:
      return "its name is \(settings.name); answering only to it is \(onOff(settings.byName))"
    case .voice: return settings.voiceChoice.title
    case .onlyMyVoice:
      return settings.onlyMyVoice && !hasLearntVoice
        ? "on, but it hasn't learnt the voice yet" : onOff(settings.onlyMyVoice)
    case .replies: return replies.name
    case .captions: return onOff(settings.transcript)
    case .sleep: return settings.quietSleep.name
    case .carryOn: return settings.remember.name
    case .appGuides: return guides == 0 ? "none yet" : "\(guides) kept"
    case .pace: return pace.name
    case .screens: return isOnOneScreen ? "one screen only" : "every screen"
    case .hiddenApps: return "\(settings.hiddenApps.count) added, besides password managers"
    case .watching: return "at most \(settings.videoChecks) checks for each video"
    case .jobsAtOnce: return "at most \(settings.jobsAtOnce) at work at once"
    case .projectsFolder:
      return settings.projects == nil ? "the usual one, Developer in the home folder" : "one the user chose"
    case .codingNotices:
      return (settings.agentWaits && hearsWaits ? "on" : "off")
        + (notices.isEmpty
          ? "; no app's notices are added" : "; notices are added for " + notices.joined(separator: " and "))
    case .standingOrders: return settings.orders ? "on" : Self.turnedOnByAsking
    case .messages:
      return "answering works; being told of one is " + (settings.orders ? "on" : Self.turnedOnByAsking)
    case .home, .cameras:
      return doors.home.inUse != nil
        ? "connected" : doors.home.account == nil ? "off: not connected" : "off: connected, but switched off"
    case .connectors:
      let (on, all) = (doors.connectorsInUse.count, doors.servers.count)
      return all == 0 ? "off: none connected" : on == 0 ? "off: \(all) added, all switched off" : "\(on) in use"
    case .reminders: return onOff(doors.planner)
    case .findFiles: return onOff(doors.files)
    case .shortcuts: return doors.useShortcuts ? "on, \(doors.shortcuts.count) added" : "off"
    case .scripts: return onOff(doors.scripts)
    case .notebook: return settings.notebook ? "on" : Self.turnedOnByAsking
    case .routines: return settings.routines ? "on" : Self.turnedOnByAsking
    case .diary: return onOff(settings.diary)
    case .approvals:
      return ApprovalKind.allCases.map { "\($0.title): \(settings.approvals[$0].title)" }.joined(separator: "; ")
    case .permissions:
      return missing.isEmpty ? "all allowed" : "missing: " + missing.map(\.title).joined(separator: ", ")
    case .model:
      return "\(model), through \(connection)"
        + (isModelForNextWake ? ", from the next wake; the one before still answers" : "")
    case .usage: return usage.isEmpty ? "not known" : usage.joined(separator: "; ")
    case .colour: return settings.orbColour.name
    case .hints: return onOff(settings.firstDays.isOn)
    case .recordings: return onOff(settings.inRecordings)
    case .startAtLogin:
      return login == .needsApproval ? "on, but to be allowed in System Settings, Login Items" : onOff(login == .on)
    }
  }

  private var mute: String { key(settings.muteShortcut, HotKeyCenter.ID.mute) }
  private var type: String { key(.controlOptionW, HotKeyCenter.ID.type) }
  private var hold: String { key(.controlOptionH, HotKeyCenter.ID.hold) }
}
