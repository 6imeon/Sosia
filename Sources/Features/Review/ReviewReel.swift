import AXKit
import CoreGraphics
import Eyes
import Foundation

/// Keeps the last half minute of what is reviewed when it moves (plan 108): in a game a thing is over before anybody can say
/// so. In memory only, and only while the owner is in that window.
actor ReviewReel {
  /// Seconds kept from before they began to speak, and shown at first.
  static let back = 12.0
  static let shownBack = 4.0
  /// Seconds of their speaking that can hold it too.
  static let on = 8.0
  static let perSecond = 15
  /// When the Mac is hot or saving its battery: the game matters more.
  static let sparedPerSecond = 4
  /// How often passwords are looked for. What came since the last clear look isn't used.
  static let step: Duration = .seconds(2)

  private let film: any Filming
  private let sight: ReviewSight
  /// The window to film now. Nil while there is none.
  private let place: @Sendable () -> (app: AppInfo, window: CGWindowID, frame: CGRect)?
  private let isWanted: @Sendable () -> Bool
  private var loop: Task<Void, Never>?
  /// `next` films now, and ends that itself.
  private var isLooking = false

  init(
    film: any Filming, sight: ReviewSight, isWanted: @escaping @Sendable () -> Bool,
    place: @escaping @Sendable () -> (app: AppInfo, window: CGWindowID, frame: CGRect)?
  ) {
    (self.film, self.sight, self.isWanted, self.place) = (film, sight, isWanted, place)
  }

  /// Something changed: it begins, goes on or ends, as things are by now.
  func follow() async {
    guard !isLooking else { return }
    if isWanted() {
      if loop == nil { loop = Task { await run() } }
    } else {
      loop?.cancel()
      loop = nil
      await film.stop()
    }
  }

  private func run() async {
    while !Task.isCancelled {
      if let now = place() {
        _ = await films(now.app, now.window, now.frame)
      } else {
        part = nil
        await film.stop()
      }
      try? await Task.sleep(for: Self.step)
    }
  }

  private var perSecond: Int { sight.isSpared() ? Self.sparedPerSecond : Self.perSecond }

  /// The part of the window that is filmed: in a browser, the page alone.
  private var part: CGRect?

  private func films(_ app: AppInfo, _ window: CGWindowID, _ frame: CGRect) async -> Bool {
    // Where the page is can't be told for a moment: what is filmed goes on, and isn't used unless it was the page.
    guard let part = await sight.area(app, frame).rect?.offsetBy(dx: -frame.minX, dy: -frame.minY) ?? part else {
      return false
    }
    self.part = part
    guard await film.film(window, part, perSecond: perSecond) else { return false }
    await look(app, frame)
    return true
  }

  /// Clear: no password is on show, and the page is where it is filmed. What came since the last clear look isn't used.
  private func look(_ app: AppInfo, _ frame: CGRect) async {
    let time = FilmClock.now
    let layout = await sight.layout(app, frame)
    await film.looked(at: time, isClear: layout?.secrets == [] && layout?.part == part)
  }

  /// What was on the screen round something they said. Nil when nothing was kept.
  func clip(began: Double, ended: Double) async -> FilmClip? {
    guard loop != nil, let now = place() else { return nil }
    await look(now.app, now.frame)
    return await film.clip(from: began - Self.back, to: min(ended, began + Self.on))
  }

  /// The next seconds of a window, for looking at it again (plan 107). Nil when it can't be filmed, they left it, or
  /// `isOver`.
  func next(
    _ seconds: Double, of app: AppInfo, _ window: CGWindowID, _ frame: CGRect, isOver: @Sendable () -> Bool
  ) async -> FilmClip? {
    guard loop == nil, !isLooking else { return nil }
    isLooking = true
    let clip = await filmed(seconds, app, window, frame) { [sight] in
      isOver() || Task.isCancelled || sight.front() != app.pid || sight.window(app.pid, nil)?.id != window
    }
    await film.stop()
    isLooking = false
    await follow()
    return clip
  }

  private func filmed(
    _ seconds: Double, _ app: AppInfo, _ window: CGWindowID, _ frame: CGRect, isOver: @Sendable () -> Bool
  ) async -> FilmClip? {
    part = nil
    guard await films(app, window, frame) else { return nil }
    let start = FilmClock.now
    var looked = -Double.infinity
    while FilmClock.now - start < seconds {
      guard !isOver() else { return nil }
      if FilmClock.now - looked >= Double(Self.step.components.seconds) {
        looked = FilmClock.now
        await look(app, frame)
      }
      try? await Task.sleep(for: .milliseconds(250))
    }
    await look(app, frame)
    return isOver() ? nil : await film.clip(from: start, to: FilmClock.now)
  }
}

/// A movement as one still picture, for the list and for the model.
nonisolated struct ReviewStrip: Sendable {
  var jpeg: Data
  /// Smaller, for the model.
  var forModel: Data

  /// `from` and `to` are the clip's own seconds; `zero` is what the times on it count from.
  static func make(
    _ clip: FilmClip, from: Double, to: Double, zero: Double, round: CGPoint? = nil, width: CGFloat = 1_280
  ) async -> ReviewStrip? {
    let start = max(from, clip.start)
    let stills = await clip.stills(FilmStrip.times(from: start, to: max(start, min(to, clip.end))))
    guard let strip = FilmStrip.draw(stills, zero: zero, round: round) else { return nil }
    let share = min(1, width / CGFloat(strip.width))
    let small = CGSize(width: CGFloat(strip.width) * share, height: CGFloat(strip.height) * share)
    guard let jpeg = ImageEncoder.jpeg(strip),
      let forModel = ImageEncoder.scaled(strip, to: small).flatMap({ ImageEncoder.jpeg($0, quality: 0.7) })
    else { return nil }
    return ReviewStrip(jpeg: jpeg, forModel: forModel)
  }
}
