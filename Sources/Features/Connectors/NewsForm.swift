import Foundation
import Observation
import WidgetFacts

/// The connectors' window's side of the news (plan 114): which papers are on, and the owner's own addresses.
@Observable
final class NewsForm {
  private(set) var setting: NewsSetting
  /// The myFT link, and another site's feed, as typed.
  var mine = ""
  var address = ""
  /// The one being looked at now.
  private(set) var isChecking = false
  private(set) var mineProblem: String?
  private(set) var problem: String?

  @ObservationIgnored private let saved: () -> NewsSetting
  @ObservationIgnored private let save: (NewsSetting) -> Void
  @ObservationIgnored private let reader: NewsReader
  @ObservationIgnored private let keep: (String, String) throws -> Void
  @ObservationIgnored private let forget: (String) throws -> Void

  init(
    saved: @escaping () -> NewsSetting = { NewsSetting() }, save: @escaping (NewsSetting) -> Void = { _ in },
    reader: NewsReader = NewsReader(setting: { NewsSetting() }),
    keep: @escaping (_ address: String, _ source: String) throws -> Void = {
      try APIKeyStore.news($1).save(text: $0)
    },
    forget: @escaping (String) throws -> Void = { try APIKeyStore.news($0).remove() }
  ) {
    (self.saved, self.save, self.reader, self.keep, self.forget) = (saved, save, reader, keep, forget)
    setting = saved()
  }

  func refresh() { setting = saved() }

  /// The window has closed: what was half typed goes.
  func rest() { (mine, address, mineProblem, problem) = ("", "", nil, nil) }

  /// Onto what is saved: a card may have changed it.
  private func change(_ edit: (inout NewsSetting) -> Void) {
    var new = saved()
    edit(&new)
    setting = new
    save(new)
  }

  func set(_ source: String, on: Bool) { change { $0.set(source, on: on) } }
  func setMinesFirst(_ isFirst: Bool) { change { $0.minesFirst = isFirst } }

  var canAddMine: Bool { !isChecking && !mine.trimmingCharacters(in: .whitespaces).isEmpty }
  var canAdd: Bool { !isChecking && !address.trimmingCharacters(in: .whitespaces).isEmpty }

  func addMine() async {
    guard canAddMine else { return }
    (isChecking, mineProblem) = (true, nil)
    defer { isChecking = false }
    do {
      try keep(try await reader.checkMine(mine), NewsSource.ft.id)
      mine = ""
      change { ($0.hasMine, $0.minesFirst) = (true, true) }
    } catch { mineProblem = Self.words(error) }
  }

  func removeMine() {
    change { ($0.hasMine, $0.minesFirst) = (false, false) }
    do { try forget(NewsSource.ft.id) } catch { mineProblem = Self.left }
  }

  func add() async {
    guard canAdd else { return }
    (isChecking, problem) = (true, nil)
    defer { isChecking = false }
    do {
      let (feed, place) = try await reader.check(address)
      guard !setting.sources.contains(where: { $0.name.lowercased() == feed.name.lowercased() }) else {
        throw WidgetTrouble("You have \(feed.name) already.")
      }
      try keep(place, feed.id)
      address = ""
      change { $0.add(feed) }
    } catch { problem = Self.words(error) }
  }

  func remove(_ source: String) {
    change { $0.remove(source) }
    do { try forget(source) } catch { problem = Self.left }
  }

  private static let left =
    "Its address couldn’t be taken out of your Keychain. In Keychain Access it is “Sosia: news address”."

  private static func words(_ error: any Error) -> String {
    (error as? WidgetTrouble)?.words ?? "It couldn’t be kept in your Keychain."
  }
}
