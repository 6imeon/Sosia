import AXKit
import AppKit
import CoreGraphics
import Eyes
import Foundation
import Hands

/// How a review sees the window (plan 106). Tests give their own.
nonisolated struct ReviewSight: Sendable {
  /// Screen Recording is allowed.
  var maySee: @Sendable () -> Bool = { true }
  /// The window as it is, or a part of it counted from its top left, a password field in it too: only `shoot` may use this.
  var capture: @Sendable (_ app: pid_t, _ window: CGWindowID?, _ part: CGRect?) async -> WindowShot?
  /// The password fields on show in the window at a place. Nil when nobody can be sure.
  var secrets: @Sendable (AppInfo, CGRect) async -> [CGRect]?
  /// What of the window at a place may be in a picture.
  var area: @Sendable (AppInfo, CGRect) async -> Area = { .page($1) }
  var read: @Sendable (AppInfo, CGRect?) async -> WindowReading
  var under: @Sendable (CGPoint, AppInfo) async -> PointedAt?
  var pointer: @Sendable () -> CGPoint?
  /// The app whose window is under a point.
  var owner: @Sendable (CGPoint) -> pid_t?
  var front: @Sendable () -> pid_t?
  /// An app's window, the one named or its frontmost, and where it is.
  var window: @Sendable (pid_t, CGWindowID?) -> (id: CGWindowID, frame: CGRect)?
  /// Which slide a deck is at, from an app that says so.
  var slide: @Sendable (AppInfo) async -> ReviewPlace.Slide? = { _ in nil }
  /// It calls itself a game.
  var isGame: @Sendable (AppInfo) -> Bool = { _ in false }
  /// The Mac is hot, or saves its battery.
  var isSpared: @Sendable () -> Bool = { false }

  enum Area: Sendable, Equatable {
    /// This part of the screen: all of a window, or the page alone in a browser. Its tabs, bookmarks and address are the
    /// owner's own.
    case page(CGRect)
    /// It is a browser, and nobody can say where its page is.
    case unsure

    var rect: CGRect? { if case .page(let rect) = self { rect } else { nil } }
  }

  /// `isBrowser`: by an app's bundle.
  static func real(_ eyes: Snapshotter, isBrowser: @escaping @Sendable (String) -> Bool) -> ReviewSight {
    let camera = WindowCamera()
    return ReviewSight(
      maySee: { ScreenCapture.allowed },
      capture: { await camera.shoot($0, named: $1, part: $2) }, secrets: { await eyes.secrets(of: $0, at: $1) },
      area: { app, frame in
        guard let id = app.bundleID, isBrowser(id) else { return .page(frame) }
        return await eyes.page(of: app, at: frame).map(Area.page) ?? .unsure
      },
      read: { await eyes.reading(of: $0, at: $1) },
      under: { await eyes.pointedAt($0, in: $1) }, pointer: { CGEvent(source: nil)?.location },
      owner: { WindowOwner.window(at: $0)?.app.pid }, front: { Apps.front()?.pid },
      window: { WindowCamera.window(of: $0, named: $1) }, slide: { await Deck.slide(in: $0) },
      isGame: { app in
        let bundle = NSRunningApplication(processIdentifier: app.pid)?.bundleURL.flatMap(Bundle.init(url:))
        let kind = bundle?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String
        return kind?.hasPrefix("public.app-category") == true && kind?.contains("games") == true
      },
      isSpared: {
        let mac = ProcessInfo.processInfo
        return mac.isLowPowerModeEnabled || mac.thermalState == .serious || mac.thermalState == .critical
      })
  }

  /// How a window is laid out: what may show of it, and what in that may not.
  struct Layout: Equatable {
    var window: CGRect
    var area: CGRect
    var secrets: [CGRect]

    /// The area, counted from the window's top left.
    var part: CGRect { area.offsetBy(dx: -window.minX, dy: -window.minY) }
  }

  func layout(_ app: AppInfo, _ window: CGRect) async -> Layout? {
    guard let area = await area(app, window).rect, let secrets = await secrets(app, window) else { return nil }
    return Layout(window: window, area: area, secrets: secrets)
  }

  /// A picture that may be kept: in a browser the page alone, and password fields are painted over. Both are looked for before
  /// it and after it, and must be in the same places, or a page that moved in between could show what it shouldn't. Nil when
  /// that can't be told.
  func shoot(_ app: AppInfo, _ window: CGWindowID?) async -> WindowShot? {
    guard let frame = self.window(app.pid, window)?.frame, var before = await layout(app, frame) else { return nil }
    for _ in 0..<Self.tries {
      guard !Task.isCancelled, let shot = await capture(app.pid, window, before.part),
        let frame = self.window(app.pid, window)?.frame, let after = await layout(app, frame)
      else { return nil }
      if before == after { return shot.covering(after.secrets) }
      before = after
    }
    return nil
  }

  private static let tries = 3
}

/// The deck in front in Keynote. It answers only its own scripting, so macOS asks the owner once whether Sosia may.
nonisolated enum Deck {
  static let keynote: Set = ["com.apple.iWork.Keynote", "com.apple.Keynote"]

  static func slide(in app: AppInfo) async -> ReviewPlace.Slide? {
    guard let id = app.bundleID, keynote.contains(id) else { return nil }
    let script = """
      tell application id "\(id)" to tell front document
      set here to current slide
      set said to ""
      try
      set said to object text of default title item of here
      end try
      return ((slide number of here) as text) & linefeed & said
      end tell
      """
    return (try? await Scripts.run(script) { false }).flatMap(read)
  }

  static func read(_ text: String) -> ReviewPlace.Slide? {
    let lines = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
    guard let number = lines.first.flatMap({ Int($0.trimmingCharacters(in: .whitespaces)) }) else { return nil }
    let title = lines.dropFirst().first.map { DataWords.plain(String($0), 80) } ?? ""
    return .init(number: number, title: title.isEmpty ? nil : title)
  }
}

/// One thing being said: the window as it was at the first sound, and what the pointer rested on until the last. It looks
/// from the first sound to the last and at no other time.
actor ReviewWatch {
  /// A place the pointer rested, with the window as it was then.
  private struct Rest {
    var at: CGPoint
    var on: PointedAt?
    var shot: WindowShot?
    var time: Duration
  }

  static let step: Duration = .milliseconds(80)
  /// How long the pointer stays before what is under it counts.
  static let still: Duration = .milliseconds(240)
  static let near: CGFloat = 14
  static let longest: Duration = .seconds(60)
  private static let mostRests = 8
  private static let deckTime: Duration = .milliseconds(1_200)

  /// The first sound, on the film's clock.
  nonisolated let began = FilmClock.now
  private let app: AppInfo
  private let window: CGWindowID?
  private let sight: ReviewSight
  /// The review is still on: once it isn't, nothing more is looked at.
  private let isWanted: @Sendable () -> Bool
  private let first: Task<WindowShot?, Never>
  private let reading: Task<WindowReading, Never>
  private let slide: Task<ReviewPlace.Slide?, Never>
  private var following: Task<Void, Never>?
  private var rests: [Rest] = []

  init(
    _ app: AppInfo, window: CGWindowID?, sight: ReviewSight, isWanted: @escaping @Sendable () -> Bool = { true }
  ) {
    (self.app, self.window, self.sight, self.isWanted) = (app, window, sight, isWanted)
    first = Task { await sight.shoot(app, window) }
    reading = Task { await sight.read(app, sight.window(app.pid, window)?.frame) }
    slide = Task { await sight.slide(app) }
  }

  func follow() {
    guard following == nil else { return }
    following = Task { await rest() }
  }

  /// It came to nothing.
  func drop() {
    following?.cancel()
    first.cancel()
    reading.cancel()
    slide.cancel()
    rests = []
  }

  private func rest() async {
    let end = ContinuousClock.now + Self.longest
    var (anchor, since, isCounted) = (CGPoint(x: -9_999, y: -9_999), ContinuousClock.now, false)
    while !Task.isCancelled, isWanted(), .now < end {
      if let here = sight.pointer() {
        if hypot(here.x - anchor.x, here.y - anchor.y) > Self.near {
          (anchor, since, isCounted) = (here, .now, false)
        } else if isCounted {
          rests[rests.count - 1].time = .now - since
        } else if .now - since >= Self.still, rests.count < Self.mostRests, sight.owner(here) == app.pid {
          async let shot = sight.shoot(app, window)
          async let on = sight.under(here, app)
          rests.append(Rest(at: here, on: await on, shot: await shot, time: .now - since))
          isCounted = true
        }
      }
      try? await Task.sleep(for: Self.step)
    }
  }

  /// The last word was said: what there is to keep. The picture is the one of where the pointer rested longest, else the one
  /// at the first sound; another when the window looked different by the end.
  func end() async -> ReviewDesk.Look {
    following?.cancel()
    await following?.value
    async let last = sight.shoot(app, window)
    let began = await first.value
    let read = await reading.value
    let shot = rests.max { $0.time < $1.time }?.shot ?? began
    let after = await last
    // What they pointed at outside the page is their browser's: a tab or a bookmark says too much.
    var rest = rests.max { $0.time < $1.time }
    if let place = rest?.at {
      var seen = shot?.frame
      if seen == nil, let frame = sight.window(app.pid, window)?.frame { seen = await sight.area(app, frame).rect }
      if seen?.contains(place) != true { rest = nil }
    }
    var target = rest?.on.map { ReviewTarget(role: $0.role, label: $0.label, domID: $0.domID, classes: $0.classes) }
    if let rest, let shot { target?.box = Self.box(rest.on?.frame, at: rest.at, in: shot) }
    let slide = await InTime.within(Self.deckTime) { [slide] in await slide.value }
    var look = ReviewDesk.Look(
      place: ReviewPlace(
        app: app.name, window: read.title, address: read.address.flatMap(ReviewPlace.address),
        size: (shot ?? after)?.frame.size, down: read.down, slide: slide), target: target)
    look.place.corner = shot?.frame.origin
    look.jpeg = shot.flatMap { ImageEncoder.jpeg($0.image) }
    look.closer = target?.box.flatMap { shot?.closer($0) }.flatMap { ImageEncoder.jpeg($0) }
    if let shot, let after, after.differs(from: shot) { look.after = ImageEncoder.jpeg(after.image) }
    look.forModel = shot?.boxed(target?.box, width: 1_280).flatMap { ImageEncoder.jpeg($0, quality: 0.7) }
    return look
  }

  /// What was pointed at, in the picture. Most of the window is no answer: then it is a small part round the pointer.
  static func box(_ frame: CGRect?, at point: CGPoint, in shot: WindowShot) -> CGRect? {
    let round = CGRect(x: point.x - 60, y: point.y - 40, width: 120, height: 80)
    guard let frame, let share = shot.share(of: frame), share.width * share.height < 0.5 else {
      return shot.share(of: round)
    }
    return share
  }
}
