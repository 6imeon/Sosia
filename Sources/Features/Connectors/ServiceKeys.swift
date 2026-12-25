import Brain
import Foundation

/// The keys to the connected services (plan 85). Each is renewed by one at a time, and the new one is in the Keychain before it
/// is used: some services end a connection whose old key comes a second time.
actor ServiceKeys {
  static let shared = ServiceKeys()

  /// Where one is kept, and how it is renewed. Tests give their own.
  struct Ways: Sendable {
    var read: @Sendable (Connector) throws -> ServiceKey? = { connector in
      try connector.secret.readIfAny().flatMap { try? JSONDecoder().decode(ServiceKey.self, from: Data($0.utf8)) }
    }
    var save: @Sendable (ServiceKey, Connector) throws -> Void = { key, connector in
      try connector.secret.save(text: String(decoding: JSONEncoder().encode(key), as: UTF8.self))
    }
    var remove: @Sendable (Connector) throws -> Void = { try $0.secret.remove() }
    var renew: @Sendable (ServiceKey, String) async throws -> ServiceKey = { try await ServiceSignIn.renew($0, $1) }
  }

  private let ways: Ways
  private var renewing: [String: Task<ServiceKey, any Error>] = [:]
  /// Those that turned Sosia away, key and all, until the owner signs in again.
  private var away: Set<String> = []

  init(ways: Ways = Ways()) { self.ways = ways }

  /// Keeps a new sign-in's key, or that none is needed. Gives the one it takes the place of.
  @discardableResult func keep(_ key: ServiceKey?, for connector: Connector) throws -> ServiceKey? {
    // One under way would put the old one back.
    renewing.removeValue(forKey: connector.id)?.cancel()
    let old = try ways.read(connector)
    if let key { try ways.save(key, connector) } else if old != nil { try ways.remove(connector) }
    away.remove(connector.id)
    return old
  }

  /// Off this Mac, and what was there, so that the service can be told.
  func drop(_ connector: Connector) throws -> ServiceKey? {
    renewing.removeValue(forKey: connector.id)?.cancel()
    let key = try? ways.read(connector)
    try ways.remove(connector)
    away.remove(connector.id)
    return key
  }

  /// The service took no key of Sosia's, not even a new one.
  func turnedAway(_ connector: Connector) async {
    away.insert(connector.id)
    if connector.signsIn, let key = try? ways.read(connector) { empty(key, connector) }
  }

  /// Kept, but empty: still signed out after Sosia is opened again.
  private func empty(_ key: ServiceKey, _ connector: Connector) {
    var gone = key
    (gone.access, gone.renew) = ("", nil)
    try? ways.save(gone, connector)
  }

  /// The key to send. `refused`: the service has just turned this one down.
  func key(for connector: Connector, refused: String? = nil) async throws(WebTransport.KeyProblem) -> String? {
    guard !away.contains(connector.id) else { throw .signedOut }
    guard connector.signsIn else { return nil }
    let kept: ServiceKey?
    do { kept = try ways.read(connector) } catch { throw .failed("its key can't be read from the Keychain now") }
    guard let key = kept, !key.access.isEmpty else { throw .signedOut }
    // Not the one that was refused: somebody else renewed it meanwhile.
    let isFresh = key.until.map { $0.timeIntervalSinceNow > 60 } ?? true
    if key.access != refused, isFresh || key.renew == nil { return key.access }
    let task =
      renewing[connector.id]
      ?? Task { [ways] in
        let new = try await ways.renew(key, connector.name)
        // Disconnected meanwhile: it isn't put back.
        try Task.checkCancellation()
        try ways.save(new, connector)
        return new
      }
    renewing[connector.id] = task
    let result = await task.result
    if renewing[connector.id] == task { renewing[connector.id] = nil }
    switch result {
    case .success(let new): return new.access
    case .failure(SignInFailure.signedOut):
      if let now = try? ways.read(connector), now == key { empty(key, connector) }
      throw .signedOut
    case .failure(SignInFailure.failed(let why)): throw .failed(why)
    case .failure(is APIKeyStore.Failure): throw .failed("its new key couldn't be kept in the Keychain")
    case .failure: throw .failed("\(connector.name) can't be reached now")
    }
  }
}
