import Brain
import Foundation
import Overlay
import Safety
import Speaker
import WidgetFacts

/// The owner's settings. Defaults live here and only here.
struct SosiaSettings: Codable, Equatable, Sendable {
  var wakeShortcut: KeyCombo = .controlSpace
  /// Mutes and unmutes while awake, as the island's Mute does (plan 44).
  var muteShortcut: KeyCombo = .controlOptionM
  /// A `VoiceChoice` (SPEC §6.2). Apple's voice covers a Phonon one until the model is fetched.
  var voice: String = VoiceChoice.standard.rawValue
  /// How Sosia reaches its model (plan 47). One this build doesn't have stays saved, and `Connections.with` uses the
  /// first in its place.
  var connection: ConnectionID = Connections.all.first?.id ?? .claudeCode
  /// Each connection's model, effort and fast mode, so trying another loses nothing. One never changed isn't here.
  private(set) var picks: [ConnectionID: ModelPick] = [:]
  /// The models the owner added (plan 51). Their keys are in the Keychain.
  private(set) var added: [AddedModel] = []
  /// The first launch's welcome has been shown (plan 10).
  var welcomed = false
  /// The walk through the permissions (plan 79) as it last stood, so it carries on after its restart. Nil when none is
  /// under way.
  var allowing: PermissionWalk.Record?
  /// The owner pressed Download and it isn't finished (plan 78): it carries on after a restart.
  var fetchingSpeech = false
  /// The transcript box under the island shows while awake. Off unless the owner asks for it (plan 11).
  var transcript = false
  /// How fast Sosia acts at each wake (plan 18). "Go faster" changes it until Sosia sleeps.
  var pace: Pace = .steady
  /// ReplyMode spoken, or shown on the island without a voice (plan 19). The model's `replies` tool saves it too.
  var replies: ReplyMode = .spoken
  /// The orb's colour (plan 22). The edge light, pointer and menu bar icon follow it.
  var orbColour: OrbColour = .blue
  /// Which kinds of irreversible step ask first (plan 23). Money, installs and the like always ask.
  var approvals: Approvals = .standard
  /// The screen Sosia keeps to at each wake, or nil for every screen (plan 28). The owner's words change it until
  /// Sosia sleeps.
  var screenFence: ScreenFence?
  /// The owner's answer about Claude Code's hook (plan 31), or nil if never asked.
  var claudeHook: HookOffer.Answer?
  /// The same about Codex's hook (plan 50).
  var codexHook: HookOffer.Answer?
  /// What the owner calls Sosia (plan 35). The model's `call` tool saves it too.
  var name: String = CallName.standard
  /// Answer only when called by name, and wake by name while asleep (plan 35). Off unless the owner turns it on.
  var byName = false
  /// Only the owner's voice counts, once it has been learned (plan 83). Off until the owner turns it on.
  var onlyMyVoice = false
  /// How long the conversation lasts after Sosia sleeps (plan 36). A wake within it carries on.
  var remember: RememberAfterSleep = .hour
  /// How long a quiet spell lasts before Sosia sleeps by itself, or never (plan 37).
  var quietSleep: QuietSleep = .thirtySeconds
  /// Which kinds of widget Sosia may show (plan 57). Those that send anything are off until the owner turns them on.
  var widgets = WidgetChoices()
  /// Whose headlines may be asked for (plan 114).
  var news = NewsSetting()
  /// How big the cards are (plan 115).
  var cardSize = CardSize.usual
  /// The apps Sosia never looks at, besides password managers (plan 65).
  var hiddenApps: [HiddenApp] = []
  /// Ways to do things without clicking (plan 73): all off until the owner turns them on.
  var doors = Doors()
  /// Sosia keeps what the owner asks it to remember in a file (plan 68). Off until the owner turns it on.
  var notebook = false
  /// Each job gets a line in a file (plan 70). Off until the owner turns it on.
  var diary = false
  /// The owner's routines may be used (plan 71). Off until the owner turns them on.
  var routines = false
  /// The owner's standing orders may tell them things (plan 75). Off until the owner turns them on.
  var orders = false
  /// A card says when a coding session of the owner's waits for them (plan 87). Off until the owner turns it on.
  var agentWaits = false
  /// Where jobs handed over make their folders; nil for the usual place.
  var projects: String?
  /// How many jobs handed over may be at work at once (plan 104).
  var jobsAtOnce = JobsAtOnce.standard
  /// How many checks a video that is followed may have (plan 119).
  var videoChecks = WatchLimit.standard
  /// The first wake's hello, and a few lines in the first days (plan 96).
  var firstDays = FirstDays()
  /// The first review has said what goes to the model (plan 106).
  var reviewed = false
  /// Other apps' recordings, screenshots and screen sharing show Sosia (plan 101). Off until the owner turns it on.
  var inRecordings = false
  /// What each routine's file was when the owner kept it, so one changed since can be told.
  var routineMarks: [String: String] = [:]
  /// Which presentations the owner approved, each by what is in it (plan 111).
  var showMarks: [String: String] = [:]
  /// What each presentation may answer questions from (plan 111): paths the owner let Sosia read for it.
  var showSources: [String: [String]] = [:]

  init() {}

  /// The choices for a connection: the saved ones, or what it starts with.
  nonisolated func pick(for connection: any Connection) -> ModelPick {
    picks[connection.id] ?? connection.standard
  }

  nonisolated mutating func setPick(_ pick: ModelPick, for id: ConnectionID) { picks[id] = pick }

  /// Sosia's own connections, then the ones the owner added.
  nonisolated func connections(after own: [any Connection] = Connections.all) -> [any Connection] {
    own + added.map { AddedConnection($0) }
  }

  /// Keeps an added model, in place of the one with its id.
  nonisolated mutating func keep(_ model: AddedModel) {
    if let place = added.firstIndex(where: { $0.id == model.id }) { added[place] = model } else { added.append(model) }
  }

  nonisolated mutating func removeAdded(_ id: ConnectionID) {
    added.removeAll { $0.id == id }
    picks[id] = nil
  }

  /// The name and the option together, as the talk loop shares them.
  nonisolated var calling: Calling {
    get { Calling(name: name, byName: byName) }
    set {
      name = newValue.name
      byName = newValue.byName
    }
  }

  /// The voice to speak with; the standard one if the saved name is unknown.
  nonisolated var voiceChoice: VoiceChoice { VoiceChoice(rawValue: voice) ?? .standard }

  /// The efforts the window offers. Higher ones think for longer than a spoken reply can wait.
  nonisolated static let offeredEfforts = [Effort.low, .medium, .high]

  private enum CodingKeys: String, CodingKey {
    case wakeShortcut, muteShortcut, voice, picks, added, welcomed, allowing, fetchingSpeech, transcript, pace, replies,
      orbColour,
      approvals
    case screenFence, claudeHook, codexHook, name, byName, onlyMyVoice, remember, quietSleep, widgets, news, cardSize,
      hiddenApps,
      notebook, diary,
      routines,
      routineMarks, showMarks, showSources, orders, doors, agentWaits, projects, jobsAtOnce, firstDays, inRecordings,
      reviewed, videoChecks
    /// The connection keeps the key it had when there were two brains.
    case connection = "brain"
  }

  /// One model, effort and fast mode for every brain, as saved before plan 47.
  private enum OldKeys: String, CodingKey {
    case model, effort, fast
  }

  /// The old choices, given to both of the connections there were then. Nil when there are none to carry over.
  private static func oldPick(_ decoder: any Decoder) throws -> ModelPick? {
    let old = try decoder.container(keyedBy: OldKeys.self)
    let model = try old.decodeIfPresent(String.self, forKey: .model)
    let effort = try old.decodeIfPresent(String.self, forKey: .effort)
    let fast = try old.decodeIfPresent(Bool.self, forKey: .fast)
    guard model != nil || effort != nil || fast != nil else { return nil }
    var pick = Connections.with(.claudeCode).standard
    if let model { pick.model = model }
    if let effort { pick.effort = effort }
    if let fast { pick.fast = fast }
    return pick
  }

  /// Missing keys take their defaults, so adding a setting later doesn't reset the others.
  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let defaults = SosiaSettings()
    wakeShortcut = try container.decodeIfPresent(KeyCombo.self, forKey: .wakeShortcut) ?? defaults.wakeShortcut
    muteShortcut = try container.decodeIfPresent(KeyCombo.self, forKey: .muteShortcut) ?? defaults.muteShortcut
    voice = try container.decodeIfPresent(String.self, forKey: .voice) ?? defaults.voice
    connection = (try? container.decodeIfPresent(ConnectionID.self, forKey: .connection)) ?? defaults.connection
    if let saved = try? container.decodeIfPresent([ConnectionID: ModelPick].self, forKey: .picks) {
      picks = saved
    } else if let old = try Self.oldPick(decoder) {
      for id in [ConnectionID.claudeCode, .claudeAPI] { setPick(old, for: id) }
    }
    added =
      (try? container.decodeIfPresent([Readable<AddedModel>].self, forKey: .added))?.compactMap(\.value)
      ?? defaults.added
    welcomed = try container.decodeIfPresent(Bool.self, forKey: .welcomed) ?? defaults.welcomed
    fetchingSpeech = (try? container.decodeIfPresent(Bool.self, forKey: .fetchingSpeech)) ?? defaults.fetchingSpeech
    allowing = try? container.decodeIfPresent(PermissionWalk.Record.self, forKey: .allowing)
    transcript = try container.decodeIfPresent(Bool.self, forKey: .transcript) ?? defaults.transcript
    // A pace this build doesn't know (renamed or from a newer build) falls back to Steady rather than losing every
    // other setting.
    pace = (try? container.decodeIfPresent(Pace.self, forKey: .pace)) ?? defaults.pace
    // As with the pace, a mode this build doesn't know falls back to the default.
    replies = (try? container.decodeIfPresent(ReplyMode.self, forKey: .replies)) ?? defaults.replies
    orbColour = (try? container.decodeIfPresent(OrbColour.self, forKey: .orbColour)) ?? defaults.orbColour
    // Unknown kinds and levels inside are skipped by `Approvals` itself; a value that isn't a table at all falls
    // back here.
    approvals = (try? container.decodeIfPresent(Approvals.self, forKey: .approvals)) ?? defaults.approvals
    // A limit that won't read means every screen, as the default does.
    screenFence = try? container.decodeIfPresent(ScreenFence.self, forKey: .screenFence)
    claudeHook = try? container.decodeIfPresent(HookOffer.Answer.self, forKey: .claudeHook)
    codexHook = try? container.decodeIfPresent(HookOffer.Answer.self, forKey: .codexHook)
    // A saved name that is no longer valid is kept as it is; `Calling.matcher` listens for the standard one instead.
    name = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? defaults.name
    byName = (try? container.decodeIfPresent(Bool.self, forKey: .byName)) ?? defaults.byName
    onlyMyVoice = (try? container.decodeIfPresent(Bool.self, forKey: .onlyMyVoice)) ?? defaults.onlyMyVoice
    // As with the pace, a length this build doesn't know falls back to the default.
    remember = (try? container.decodeIfPresent(RememberAfterSleep.self, forKey: .remember)) ?? defaults.remember
    quietSleep = (try? container.decodeIfPresent(QuietSleep.self, forKey: .quietSleep)) ?? defaults.quietSleep
    // Choices that won't read are forgotten, so nothing is sent until the owner chooses again.
    widgets = (try? container.decodeIfPresent(WidgetChoices.self, forKey: .widgets)) ?? defaults.widgets
    news = (try? container.decodeIfPresent(NewsSetting.self, forKey: .news)) ?? defaults.news
    cardSize = (try? container.decodeIfPresent(CardSize.self, forKey: .cardSize)) ?? defaults.cardSize
    // One that won't read doesn't take the others with it: they must stay hidden.
    hiddenApps =
      (try? container.decodeIfPresent([Readable<HiddenApp>].self, forKey: .hiddenApps))?.compactMap(\.value)
      ?? defaults.hiddenApps
    doors = (try? container.decodeIfPresent(Doors.self, forKey: .doors)) ?? defaults.doors
    notebook = (try? container.decodeIfPresent(Bool.self, forKey: .notebook)) ?? defaults.notebook
    diary = (try? container.decodeIfPresent(Bool.self, forKey: .diary)) ?? defaults.diary
    orders = (try? container.decodeIfPresent(Bool.self, forKey: .orders)) ?? defaults.orders
    agentWaits = (try? container.decodeIfPresent(Bool.self, forKey: .agentWaits)) ?? defaults.agentWaits
    firstDays = (try? container.decodeIfPresent(FirstDays.self, forKey: .firstDays)) ?? defaults.firstDays
    inRecordings = (try? container.decodeIfPresent(Bool.self, forKey: .inRecordings)) ?? defaults.inRecordings
    reviewed = (try? container.decodeIfPresent(Bool.self, forKey: .reviewed)) ?? defaults.reviewed
    projects = try? container.decodeIfPresent(String.self, forKey: .projects)
    jobsAtOnce = JobsAtOnce.kept(
      (try? container.decodeIfPresent(Int.self, forKey: .jobsAtOnce)) ?? defaults.jobsAtOnce)
    videoChecks = WatchLimit.kept(
      (try? container.decodeIfPresent(Int.self, forKey: .videoChecks)) ?? defaults.videoChecks)
    routines = (try? container.decodeIfPresent(Bool.self, forKey: .routines)) ?? defaults.routines
    showMarks = (try? container.decodeIfPresent([String: String].self, forKey: .showMarks)) ?? defaults.showMarks
    showSources =
      (try? container.decodeIfPresent([String: [String]].self, forKey: .showSources)) ?? defaults.showSources
    routineMarks =
      (try? container.decodeIfPresent([String: String].self, forKey: .routineMarks)) ?? defaults.routineMarks
  }
}

/// One entry of a saved list. One this build can't read is nil, so it doesn't take the others with it.
private nonisolated struct Readable<Value: Decodable>: Decodable {
  let value: Value?
  init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
}

/// Reads and writes `SosiaSettings` as one JSON value in UserDefaults.
final class SettingsStore {
  static let key = "settings.v1"
  private let defaults: UserDefaults

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  var settings: SosiaSettings {
    get {
      guard let data = defaults.data(forKey: Self.key) else { return SosiaSettings() }
      do {
        return try JSONDecoder().decode(SosiaSettings.self, from: data)
      } catch {
        Log.app.error("settings unreadable, using defaults: \(String(describing: error), privacy: .public)")
        return SosiaSettings()
      }
    }
    set {
      do {
        defaults.set(try JSONEncoder().encode(newValue), forKey: Self.key)
      } catch {
        Log.app.error("settings not saved: \(String(describing: error), privacy: .public)")
      }
    }
  }
}

nonisolated extension SosiaSettings {
  /// The owner's answers about each coding program's hook.
  var hookAnswers: [CodingTool: HookOffer.Answer] {
    get {
      CodingTool.allCases.reduce(into: [:]) { answers, tool in answers[tool] = self[keyPath: Self.answer(tool)] }
    }
    set { for tool in CodingTool.allCases { self[keyPath: Self.answer(tool)] = newValue[tool] } }
  }

  private static func answer(_ tool: CodingTool) -> WritableKeyPath<SosiaSettings, HookOffer.Answer?> {
    switch tool {
    case .claudeCode: \.claudeHook
    case .codex: \.codexHook
    }
  }
}
