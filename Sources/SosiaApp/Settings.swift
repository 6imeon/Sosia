import Foundation

/// The owner's settings. Defaults live here and only here.
struct SosiaSettings: Codable, Equatable, Sendable {
  var wakeShortcut: KeyCombo = .controlSpace
  /// Full model id; never an alias (docs/research/claude-code-brain.md §1).
  var model: String = "claude-opus-5-5"
  var effort: String = "low"
  var voice: String = "phonon"  // Spark's voice, Maeve (SPEC §6.2); Apple's covers it until the model is fetched

  init() {}

  private enum CodingKeys: String, CodingKey {
    case wakeShortcut, model, effort, voice
  }

  /// Missing keys take their defaults, so adding a setting later doesn't reset the others.
  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let defaults = SosiaSettings()
    wakeShortcut = try container.decodeIfPresent(KeyCombo.self, forKey: .wakeShortcut) ?? defaults.wakeShortcut
    model = try container.decodeIfPresent(String.self, forKey: .model) ?? defaults.model
    effort = try container.decodeIfPresent(String.self, forKey: .effort) ?? defaults.effort
    voice = try container.decodeIfPresent(String.self, forKey: .voice) ?? defaults.voice
  }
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
