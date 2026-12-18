import Foundation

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

  init() {}

  private enum CodingKeys: String, CodingKey {
    case wakeShortcut, model, effort, voice, brain, fast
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
  }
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
