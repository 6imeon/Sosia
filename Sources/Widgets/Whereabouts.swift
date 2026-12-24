import CoreLocation

/// Where the Mac is (plan 58). Read only for a question about "here", once My location is on, and never kept for longer
/// than five minutes or logged. macOS asks the owner itself, once.
@MainActor
public final class Whereabouts: NSObject {
  public static let shared = Whereabouts()

  private let manager = CLLocationManager()
  private var answers: [CheckedContinuation<Void, Never>] = []
  private var last: Place?
  /// The best answer so far while looking.
  private var best: CLLocation?
  private static let life: Duration = .seconds(300)
  private static let limit: Duration = .seconds(8)
  /// For the owner to answer macOS.
  private static let askLimit: Duration = .seconds(60)
  /// Near enough for the right street, in metres.
  private static let near = 150.0

  private override init() {
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
  }

  /// Has macOS ask the owner, unless it has. Returns once they have answered.
  public func ask() async {
    guard manager.authorizationStatus == .notDetermined else { return }
    await withCheckedContinuation { answer in
      answers.append(answer)
      manager.requestWhenInUseAuthorization()
      Task {
        try? await Task.sleep(for: Self.askLimit)
        answered()
      }
    }
  }

  private func answered() {
    let waiting = answers
    answers = []
    waiting.forEach { $0.resume() }
  }

  func here() async throws -> Place {
    await ask()
    try Task.checkCancellation()
    guard manager.authorizationStatus == .authorizedAlways else {
      throw WidgetTrouble(
        "macOS doesn’t let Sosia see where this Mac is. You can change that in System Settings, under Privacy & "
          + "Security, Location Services.")
    }
    if let last { return last }
    best = nil
    defer { best = nil }
    try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask {
        for try await update in CLLocationUpdate.liveUpdates() {
          if let location = update.location, await self.isEnough(location) { return }
        }
      }
      group.addTask { try await Task.sleep(for: Self.limit) }
      defer { group.cancelAll() }
      try await group.next()
    }
    guard let found = best else { throw WidgetTrouble("I couldn’t tell where this Mac is.") }
    let place = Place(
      "Here", latitude: found.coordinate.latitude, longitude: found.coordinate.longitude, isHere: true)
    last = place
    Task {
      try? await Task.sleep(for: Self.life)
      last = nil
    }
    return place
  }

  /// Keeps the closest. A first answer can be kilometres wide.
  private func isEnough(_ location: CLLocation) -> Bool {
    guard location.horizontalAccuracy >= 0 else { return false }
    if location.horizontalAccuracy < best?.horizontalAccuracy ?? .infinity { best = location }
    return location.horizontalAccuracy <= Self.near
  }
}

extension Whereabouts: CLLocationManagerDelegate {
  nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    // Called once at the start too, before the owner has answered.
    let isAnswered = manager.authorizationStatus != .notDetermined
    Task { @MainActor in
      if isAnswered { answered() }
    }
  }
}
