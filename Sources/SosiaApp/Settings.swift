import Brain
import Foundation
import Overlay
import Safety
import Speaker

/// The owner's settings. Defaults live here and only here.
struct SosiaSettings: Codable, Equatable, Sendable {
  var wakeShortcut: KeyCombo = .controlSpace
  /// Full model id; never an alias (docs/research/claude-code-brain.md §1).
  var model: String = "claude-opus-5-5"
  var effort: String = "low"
  var voice: String = "phonon"  // Spark's voice, Maeve (SPEC §6.2); Apple's covers it until the model is fetched
  /// Which brain talks to Claude. Claude Code on the Max plan stays the default (plan 09).
  var brain: BrainChoice = .claudeCode
  /// Path B's fast mode: about 2.5 times the output speed, at twice the price. Off unless the owner turns it on.
  var fast = false
  /// The first launch's welcome has been shown (plan 10).
  var welcomed = false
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
  /// What the owner calls Sosia (plan 35). The model's `call` tool saves it too.
  var name: String = CallName.standard
  /// Answer only when called by name, and wake by name while asleep (plan 35). Off unless the owner turns it on.
  var byName = false
  /// How long the conversation lasts after Sosia sleeps (plan 36). A wake within it carries on.
  var remember: RememberAfterSleep = .hour
  /// How long a quiet spell lasts before Sosia sleeps by itself, or never (plan 37).
  var quietSleep: QuietSleep = .thirtySeconds

  init() {}

  /// The name and the option together, as the talk loop shares them.
  nonisolated var calling: Calling {
    get { Calling(name: name, byName: byName) }
    set {
      name = newValue.name
      byName = newValue.byName
    }
  }

  /// Fast mode is only sent with the model that has it: `speed: "fast"` on another is an error (research
  /// finish.md §2).
  nonisolated var fastApplies: Bool { fast && ModelChoice.hasFastMode(model) }

  /// The voice to speak with; Phonon if the saved name is unknown.
  nonisolated var voiceChoice: VoiceChoice { VoiceChoice(rawValue: voice) ?? .phonon }

  /// The efforts the window offers. Higher ones think for longer than a spoken reply can wait.
  nonisolated static let offeredEfforts = [ClaudeCli.Effort.low, .medium, .high].map(\.rawValue)

  private enum CodingKeys: String, CodingKey {
    case wakeShortcut, model, effort, voice, brain, fast, welcomed, transcript, pace, replies, orbColour, approvals
    case screenFence, claudeHook, name, byName, remember, quietSleep
  }

  /// Missing keys take their defaults, so adding a setting later doesn't reset the others.
  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let defaults = SosiaSettings()
    wakeShortcut = try container.decodeIfPresent(KeyCombo.self, forKey: .wakeShortcut) ?? defaults.wakeShortcut
    model = try container.decodeIfPresent(String.self, forKey: .model) ?? defaults.model
    effort = try container.decodeIfPresent(String.self, forKey: .effort) ?? defaults.effort
    voice = try container.decodeIfPresent(String.self, forKey: .voice) ?? defaults.voice
    // A brain this version doesn't know falls back to the default, not every setting.
    brain = (try? container.decodeIfPresent(BrainChoice.self, forKey: .brain)) ?? defaults.brain
    fast = try container.decodeIfPresent(Bool.self, forKey: .fast) ?? defaults.fast
    welcomed = try container.decodeIfPresent(Bool.self, forKey: .welcomed) ?? defaults.welcomed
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
    // A saved name that is no longer valid is kept as it is; `Calling.matcher` listens for the standard one instead.
    name = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? defaults.name
    byName = (try? container.decodeIfPresent(Bool.self, forKey: .byName)) ?? defaults.byName
    // As with the pace, a length this build doesn't know falls back to the default.
    remember = (try? container.decodeIfPresent(RememberAfterSleep.self, forKey: .remember)) ?? defaults.remember
    quietSleep = (try? container.decodeIfPresent(QuietSleep.self, forKey: .quietSleep)) ?? defaults.quietSleep
  }
}

/// The models the settings window offers; both work on either path (research finish.md §2).
nonisolated enum ModelChoice: String, CaseIterable, Sendable {
  case opus = "claude-opus-5-5"
  case sonnet = "claude-sonnet-5-5"

  var label: String {
    switch self {
    case .opus: "Opus 5.5"
    case .sonnet: "Sonnet 5.5"
    }
  }

  /// Only Opus 5.5 has fast mode: `speed: "fast"` on another model is an error.
  static func hasFastMode(_ model: String) -> Bool { model == opus.rawValue }
}

/// The two ways Sosia reaches Claude (SPEC §7.1).
nonisolated enum BrainChoice: String, Codable, Sendable, CaseIterable {
  /// Path A: the `claude` CLI on the owner's Max plan.
  case claudeCode = "claude-code"
  /// Path B: the Messages API with a key from the Keychain.
  case claudeAPI = "claude-api"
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
