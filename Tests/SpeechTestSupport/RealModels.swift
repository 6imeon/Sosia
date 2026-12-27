import Foundation
import SpeechModels
import Synchronization

/// The real models, loaded once for every test that needs them, from where `scripts/fetch-models.sh` put them.
public enum RealModels {
  /// `SOSIA_TEST_MODELS=1` runs the model tests (they need about 700 MB of models and a few seconds to load), with the
  /// fixtures from `scripts/fetch-fixtures.sh`.
  public static let wanted = ProcessInfo.processInfo.environment["SOSIA_TEST_MODELS"] != nil && Fixtures.available

  private static let loaded = Mutex<Result<SpeechModelSet, any Error>?>(nil)

  /// Runs `body` with the loaded models, one caller at a time: the set isn't for concurrent use.
  public static func with<Value: Sendable>(_ body: (SpeechModelSet) throws -> Value) throws -> Value {
    try loaded.withLock { loaded in
      let models = loaded ?? Result { try SpeechModelSet.load(store: ModelStore.standard(), isPacked: false) }
      loaded = models
      return try body(models.get())
    }
  }
}
