import Foundation
import Overlay
import Testing

@testable import SosiaApp

/// The walk through the permissions (plan 79), with made-up answers instead of macOS.
@Suite struct PermissionWalkTests {
  /// What macOS would say, and what was asked for.
  private final class Mac {
    var states: [PermissionKind: PermissionState] = [
      .microphone: .notDetermined, .accessibility: .notGranted, .screenRecording: .notGranted,
    ]
    var asked: [PermissionKind] = []
    var given: [PermissionKind] = []
    var shown: [Bool] = []
    var record: PermissionWalk.Record?
    var done = 0
    var microphoneAnswer = PermissionState.granted

    func walk() -> PermissionWalk {
      let walk = PermissionWalk(
        check: { self.states[$0] ?? .granted },
        ask: { kind in
          self.asked.append(kind)
          if kind == .microphone, self.states[kind] == .notDetermined { self.states[kind] = self.microphoneAnswer }
        }, every: .milliseconds(1))
      walk.onGiven = { self.given.append($0) }
      walk.onShown = { self.shown.append($0) }
      walk.onRecord = { self.record = $0 }
      walk.onDone = { self.done += 1 }
      return walk
    }

    func until(_ what: Comment, _ met: () -> Bool) async {
      for _ in 0..<2000 where !met() { try? await Task.sleep(for: .milliseconds(1)) }
      #expect(met(), what)
    }
  }

  @Test func eachIsAskedForAsSoonAsTheLastIsGiven() async {
    let mac = Mac()
    let walk = mac.walk()
    walk.start()
    await mac.until("the switch for Accessibility is waited for") { walk.current == .accessibility }
    #expect(mac.asked == [.microphone, .accessibility])
    #expect(walk.given == [.microphone, .inputMonitoring])
    mac.states[.accessibility] = .granted
    await mac.until("Screen Recording comes last") { walk.current == .screenRecording }
    #expect(mac.record != nil)
    mac.states[.screenRecording] = .granted
    await mac.until("it is over") { mac.done == 1 }
    #expect(mac.asked == [.microphone, .accessibility, .screenRecording])
    #expect(mac.given == mac.asked)
    #expect(mac.shown == [true, false])
    #expect(mac.record == nil)
    #expect(walk.current == nil)
  }

  @Test func aRefusedMicrophoneIsNotAskedForTwice() async {
    let mac = Mac()
    mac.microphoneAnswer = .denied
    let walk = mac.walk()
    walk.start()
    await mac.until("it goes on") { walk.current == .accessibility }
    mac.states[.accessibility] = .granted
    mac.states[.screenRecording] = .granted
    await mac.until("it is over") { mac.shown.last == false }
    #expect(mac.asked.filter { $0 == .microphone }.count == 1)
    #expect(mac.done == 1)
  }

  /// "Don't Allow" is an answer after the restart too, and when the owner opens a pane again.
  @Test func aRefusalOutlastsTheRestart() async throws {
    let mac = Mac()
    mac.microphoneAnswer = .denied
    let walk = mac.walk()
    walk.start()
    await mac.until("it goes on") { walk.current == .accessibility }
    walk.start()
    mac.states[.accessibility] = .granted
    await mac.until("Screen Recording") { walk.current == .screenRecording }
    walk.willQuit()
    let record = try #require(mac.record)
    #expect(record.refused == [.microphone])
    // The old copy of Sosia is gone.
    walk.later()

    mac.states[.screenRecording] = .granted
    let next = mac.walk()
    next.carryOn(record)
    await mac.until("it is over") { mac.done == 1 }
    #expect(mac.asked.filter { $0 == .microphone }.count == 1)
  }

  /// A task may lack one while the owner types elsewhere: nothing opens until they press Start.
  @Test func anOfferOpensNothing() async {
    let mac = Mac()
    let walk = mac.walk()
    walk.offer()
    try? await Task.sleep(for: .milliseconds(20))
    #expect(mac.shown == [true])
    #expect(mac.asked.isEmpty)
    #expect(mac.record == nil)
    walk.start()
    await mac.until("it begins") { walk.current == .accessibility }
    let asked = mac.asked
    walk.offer()
    #expect(mac.asked == asked)
    walk.later()
  }

  @Test func inputMonitoringIsAskedForOnlyWhenMacOSWantsIt() async {
    let mac = Mac()
    let walk = mac.walk()
    walk.offer()
    #expect(walk.listed == [.microphone, .accessibility, .screenRecording])
    mac.states[.inputMonitoring] = .notGranted
    walk.start()
    await mac.until("it waits") { walk.current == .accessibility }
    #expect(walk.listed.contains(.inputMonitoring))
    mac.states[.accessibility] = .granted
    await mac.until("before Screen Recording") { walk.current == .inputMonitoring }
    walk.later()
  }

  @Test func theToolsOfferItOncePerLaunch() async {
    let presenter = ToolPresenter(overlay: Overlay())
    var offers = 0
    presenter.askAll = { offers += 1 }
    // Whatever this Mac has given the tests: only what is missing is asked for.
    let missing = PermissionKind.allCases.filter { Permissions.check($0) != .granted }
    for kind in missing + missing { presenter.ask(kind) }
    try? await Task.sleep(for: .milliseconds(50))
    #expect(offers == (missing.isEmpty ? 0 : 1))
  }

  /// Turning on a microphone refused earlier makes macOS quit Sosia, so it waits for the others.
  @Test func aMicrophoneRefusedEarlierComesLast() async {
    let mac = Mac()
    mac.states[.microphone] = .denied
    let walk = mac.walk()
    walk.start()
    await mac.until("Accessibility first") { walk.current == .accessibility }
    mac.states[.accessibility] = .granted
    await mac.until("then Screen Recording") { walk.current == .screenRecording }
    mac.states[.screenRecording] = .granted
    await mac.until("then the microphone") { walk.current == .microphone }
    walk.later()
  }

  @Test func laterEndsIt() async {
    let mac = Mac()
    let walk = mac.walk()
    walk.start()
    await mac.until("it waits") { walk.current == .accessibility }
    walk.later()
    #expect(walk.current == nil)
    #expect(mac.shown == [true, false])
    #expect(mac.record == nil)
    mac.states[.accessibility] = .granted
    try? await Task.sleep(for: .milliseconds(20))
    #expect(mac.asked == [.microphone, .accessibility])
  }

  @Test func pressingAgainAsksAgainForTheSameOne() async {
    let mac = Mac()
    let walk = mac.walk()
    walk.start()
    await mac.until("it waits") { walk.current == .accessibility }
    walk.start()
    await mac.until("asked again") { mac.asked == [.microphone, .accessibility, .accessibility] }
    #expect(mac.record != nil)
    walk.later()
  }

  @Test func itCarriesOnAfterARestartButNotDaysLater() {
    let record = PermissionWalk.Record(at: Date(timeIntervalSince1970: 1_000_000))
    #expect(record.carriesOn(now: record.at.addingTimeInterval(30)))
    #expect(!record.carriesOn(now: record.at.addingTimeInterval(86_400)))
    // The clock was put back.
    #expect(!record.carriesOn(now: record.at.addingTimeInterval(-60)))
  }

  /// Someone slow with the switches still comes back to the card.
  @Test func quittingCountsFromNow() async throws {
    let mac = Mac()
    let walk = mac.walk()
    walk.carryOn(PermissionWalk.Record(at: Date(timeIntervalSinceNow: -599)))
    walk.willQuit()
    #expect(try #require(mac.record).at.timeIntervalSinceNow > -5)
    walk.later()
    walk.willQuit()
    #expect(mac.record == nil)
  }

  /// macOS may tell apps to look before it has saved the change, so Sosia has it tell them once more; but never in
  /// answer to an echo, or two copies would go on for ever.
  @Test func aChangedSwitchIsLookedAtTwice() async {
    var sent = 0
    let recheck = TrustRecheck(wait: .milliseconds(5), send: { sent += 1 })
    recheck.changed(from: TrustRecheck.echo)
    try? await Task.sleep(for: .milliseconds(40))
    #expect(sent == 0)
    recheck.changed(from: nil)
    recheck.changed(from: nil)
    for _ in 0..<400 where sent == 0 { try? await Task.sleep(for: .milliseconds(5)) }
    try? await Task.sleep(for: .milliseconds(40))
    #expect(sent == 1)
  }

  @Test func itIsKeptWithTheSettings() throws {
    var settings = SosiaSettings()
    settings.allowing = PermissionWalk.Record(at: Date(timeIntervalSince1970: 1_000_000), refused: [.microphone])
    let read = try JSONDecoder().decode(SosiaSettings.self, from: JSONEncoder().encode(settings))
    #expect(read.allowing == settings.allowing)
  }
}
