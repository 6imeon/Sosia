import AXKit
import ApplicationServices
import Foundation
import Safety

/// A control as it was before a step changed it, so that it can be put back (plan 77). What it held stays in memory.
public struct HeldControl: Sendable, Equatable {
  public enum Kind: Sendable { case field, area, toggle }
  public var key: Int
  public var kind: Kind
  public var label: String?
  public var app: AppInfo
  /// What it held; a toggle's is "1" or "0".
  public var before: String

  public init(key: Int, kind: Kind, label: String?, app: AppInfo, before: String) {
    (self.key, self.kind, self.label, self.app, self.before) = (key, kind, label, app, before)
  }
}

public enum PutBackEnd: Sendable, Equatable {
  case back
  /// It no longer holds what the step left in it.
  case changedSince
  case gone
  case couldnt
}

extension Hands {
  /// More than this isn't kept.
  static let heldLimit = 20_000

  /// The control a step is about to change: `id`, or the one with the keyboard. Nil for one that can't be put back exactly,
  /// and for a password field.
  public func hold(_ id: ElementID?, in app: AppInfo) async -> HeldControl? {
    await ax.run { service in
      let element = id.flatMap { try? service.entry($0).element } ?? (id == nil ? Self.focus(app.pid) : nil)
      guard let element, let (kind, value) = Self.held(element) else { return nil }
      let label = AXFacts.read(element, app: app).label
      return HeldControl(key: service.hold(element), kind: kind, label: label, app: app, before: value)
    }
  }

  /// What it holds now; nil when it has gone.
  public func value(of held: HeldControl) async -> String? {
    await ax.run { service in service.held(held.key).flatMap(Self.held)?.value }
  }

  public func letGo(_ held: [HeldControl]) async {
    await ax.run { service in service.letGo(held.map(\.key)) }
  }

  /// Where it is (Quartz).
  public func frame(of held: HeldControl) async -> CGRect? {
    await ax.run { service in service.held(held.key).flatMap(AXRead.frame) }
  }

  /// Puts it back as it was, in one go, and looks that it is. Only if it still holds `after`: what the owner has done since is
  /// theirs. No key is pressed: an app's own undo could take back the owner's work, or stop half way.
  public func putBack(_ held: HeldControl, after: String) async throws(HandsError) -> PutBackEnd {
    guard let now = await value(of: held) else { return .gone }
    guard now == after else { return .changedSince }
    return try await run { _ in
      let isTold = await ax.run { service -> Bool in
        guard let element = service.held(held.key) else { return false }
        switch held.kind {
        case .toggle: return (try? AXActions.perform(.press, on: element)) != nil
        case .field: return (try? AXActions.perform(.setValue(held.before), on: element)) != nil
        case .area: return Self.replace(TextChange(from: after, to: held.before), in: element)
        }
      }
      guard isTold else { return .couldnt }
      return await becomes(held.before, held) ? .back : .couldnt
    }
  }

  /// Changes only the part of a page of text that differs, so the rest keeps its fonts.
  private static func replace(_ change: TextChange, in element: AXUIElement) -> Bool {
    var range = CFRange(location: change.at, length: change.length)
    guard AXActions.settable(element, kAXSelectedTextRangeAttribute),
      AXActions.settable(element, kAXSelectedTextAttribute),
      let value = AXValueCreate(.cfRange, &range),
      AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, value) == .success
    else { return false }
    // The very part: an app that ignored the selection would write over something else.
    guard let set = AXRead.copy(element, kAXSelectedTextRangeAttribute), CFGetTypeID(set) == AXValueGetTypeID() else {
      return false
    }
    var got = CFRange()
    AXValueGetValue(unsafeDowncast(set, to: AXValue.self), .cfRange, &got)
    guard got.location == range.location, got.length == range.length else { return false }
    return AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, change.with as CFString)
      == .success
  }

  private func becomes(_ value: String, _ held: HeldControl) async -> Bool {
    for _ in 0..<15 {
      if await self.value(of: held) == value { return true }
      try? await Task.sleep(for: .milliseconds(20))
    }
    return false
  }

  private static func focus(_ pid: pid_t) -> AXUIElement? {
    AXRead.element(AXRead.app(pid), kAXFocusedUIElementAttribute)
  }

  private static func held(_ element: AXUIElement) -> (kind: HeldControl.Kind, value: String)? {
    let role = AXRead.string(AXRead.copy(element, kAXRoleAttribute))
    guard
      !AXRead.isSecure(
        role: role, subrole: AXRead.string(AXRead.copy(element, kAXSubroleAttribute)),
        roleDescription: AXRead.string(AXRead.copy(element, kAXRoleDescriptionAttribute)))
    else { return nil }
    let value = AXRead.copy(element, kAXValueAttribute)
    switch role {
    case kAXCheckBoxRole:
      // Neither on nor off can't be had back with a press.
      guard let value, CFGetTypeID(value) != CFNumberGetTypeID() || (value as? Int).map({ $0 < 2 }) == true else {
        return nil
      }
      return AXRead.bool(value).map { (.toggle, $0 ? "1" : "0") }
    case kAXTextFieldRole, kAXComboBoxRole, kAXTextAreaRole:
      guard let text = AXRead.string(value), text.count <= heldLimit else { return nil }
      if role == kAXTextAreaRole { return (.area, text) }
      return AXActions.settable(element, kAXValueAttribute) ? (.field, text) : nil
    default: return nil
    }
  }
}

/// The one part of a text that differs from another, counted as accessibility does, in UTF-16.
struct TextChange: Equatable {
  var at: Int
  var length: Int
  var with: String

  init(from: String, to: String) {
    let (old, new) = (Array(from), Array(to))
    var start = 0
    while start < min(old.count, new.count), old[start] == new[start] { start += 1 }
    var end = 0
    while end < min(old.count, new.count) - start, old[old.count - 1 - end] == new[new.count - 1 - end] { end += 1 }
    at = String(old[..<start]).utf16.count
    length = String(old[start..<(old.count - end)]).utf16.count
    with = String(new[start..<(new.count - end)])
  }
}
