import ApplicationServices
import CoreGraphics

// Reading the accessibility API (docs/research/eyes-hands-safety.md §1.2, §2.2). Every function here is synchronous
// IPC into another app: call them only on `AXService`'s queue.

/// Why an accessibility call failed, in the terms the tools report.
public enum AXFailure: Error, Sendable, Equatable {
  /// The id isn't from the latest two snapshots, or the element has gone.
  case staleID
  /// Wrong verb for this element.
  case unsupported
  /// The attribute can't be set.
  case unsettable
  /// The app is busy or timed out.
  case busy
  /// Accessibility isn't granted to Sosia.
  case notTrusted
  /// The app returned nothing useful.
  case noValue
  case failed(Int32)

  public init(_ error: AXError) {
    switch error {
    case .invalidUIElement, .invalidUIElementObserver: self = .staleID
    case .actionUnsupported, .attributeUnsupported, .parameterizedAttributeUnsupported: self = .unsupported
    case .cannotComplete: self = .busy
    case .apiDisabled: self = .notTrusted
    case .noValue: self = .noValue
    default: self = .failed(error.rawValue)
    }
  }

  /// Short words for a tool result.
  public var words: String {
    switch self {
    case .staleID: "stale_id: that element is gone or the id is from an old snapshot"
    case .unsupported: "unsupported: the element doesn't take that action"
    case .unsettable: "unsettable: the element's value can't be set"
    case .busy: "busy: the app didn't answer in time"
    case .notTrusted: "not_trusted: Sosia doesn't have Accessibility permission"
    case .noValue: "no_value"
    case .failed(let code): "failed: accessibility error \(code)"
    }
  }
}

/// The attributes read for every element, in one batched call (research §1.2).
public enum AXNames {
  public static let walk: [String] = [
    kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute,
    kAXPlaceholderValueAttribute, kAXIdentifierAttribute, kAXHelpAttribute, kAXPositionAttribute,
    kAXSizeAttribute, kAXEnabledAttribute, kAXFocusedAttribute, kAXSelectedAttribute, kAXExpandedAttribute,
    "AXHidden",
  ]

  public enum Index: Int {
    case role, subrole, title, description, value, placeholder, identifier, help, position, size, enabled,
      focused, selected, expanded, hidden
  }
}

public enum AXRead {
  /// How long one call may wait for a busy app (research §1.1); the default is several seconds.
  public static let timeout: Float = 0.3

  public static func app(_ pid: pid_t) -> AXUIElement {
    let element = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(element, timeout)
    return element
  }

  public static func systemWide() -> AXUIElement {
    let element = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(element, timeout)
    return element
  }

  public static func copy(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
    return value
  }

  /// One IPC for many attributes. A missing attribute comes back as nil in its place.
  public static func multiple(_ element: AXUIElement, _ attributes: [String]) -> [CFTypeRef?] {
    var values: CFArray?
    let result = AXUIElementCopyMultipleAttributeValues(
      element, attributes as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &values)
    guard result == .success, let array = values as [AnyObject]?, array.count == attributes.count else {
      return attributes.map { copy(element, $0) }
    }
    return array.map { item in
      // Errors come back in place as an AXValue of type .axError.
      if CFGetTypeID(item) == AXValueGetTypeID(), AXValueGetType(unsafeDowncast(item, to: AXValue.self)) == .axError {
        return nil
      }
      return item
    }
  }

  /// At most `limit` values of an array attribute, such as `AXChildren` or `AXVisibleRows`.
  public static func elements(_ element: AXUIElement, _ attribute: String, limit: Int) -> [AXUIElement] {
    var values: CFArray?
    let result = AXUIElementCopyAttributeValues(element, attribute as CFString, 0, limit, &values)
    guard result == .success, let array = values as [AnyObject]? else { return [] }
    return array.compactMap { item in
      CFGetTypeID(item) == AXUIElementGetTypeID() ? unsafeDowncast(item, to: AXUIElement.self) : nil
    }
  }

  public static func count(_ element: AXUIElement, _ attribute: String) -> Int? {
    var count: CFIndex = 0
    guard AXUIElementGetAttributeValueCount(element, attribute as CFString, &count) == .success else { return nil }
    return count
  }

  public static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
    guard let value = copy(element, attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return unsafeDowncast(value, to: AXUIElement.self)
  }

  // MARK: Decoding

  public static func string(_ value: CFTypeRef?) -> String? {
    guard let value, CFGetTypeID(value) == CFStringGetTypeID() else { return nil }
    return unsafeDowncast(value, to: CFString.self) as String
  }

  public static func bool(_ value: CFTypeRef?) -> Bool? {
    guard let value else { return nil }
    if CFGetTypeID(value) == CFBooleanGetTypeID() {
      return CFBooleanGetValue(unsafeDowncast(value, to: CFBoolean.self))
    }
    if CFGetTypeID(value) == CFNumberGetTypeID() { return number(value).map { $0 != 0 } }
    return nil
  }

  public static func number(_ value: CFTypeRef?) -> Double? {
    guard let value, CFGetTypeID(value) == CFNumberGetTypeID() else { return nil }
    var out = 0.0
    guard CFNumberGetValue(unsafeDowncast(value, to: CFNumber.self), .doubleType, &out) else { return nil }
    return out
  }

  public static func point(_ value: CFTypeRef?) -> CGPoint? {
    var out = CGPoint.zero
    guard let axValue = axValue(value, .cgPoint), AXValueGetValue(axValue, .cgPoint, &out) else { return nil }
    return out
  }

  public static func size(_ value: CFTypeRef?) -> CGSize? {
    var out = CGSize.zero
    guard let axValue = axValue(value, .cgSize), AXValueGetValue(axValue, .cgSize, &out) else { return nil }
    return out
  }

  private static func axValue(_ value: CFTypeRef?, _ type: AXValueType) -> AXValue? {
    guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
    let axValue = unsafeDowncast(value, to: AXValue.self)
    return AXValueGetType(axValue) == type ? axValue : nil
  }

  /// The element's frame in Quartz global points.
  public static func frame(_ element: AXUIElement) -> CGRect? {
    let values = multiple(element, [kAXPositionAttribute, kAXSizeAttribute])
    guard let origin = point(values[0]), let size = size(values[1]) else { return nil }
    return CGRect(origin: origin, size: size)
  }

  /// An app's window to look at or act in: the focused one, else the main one, else the first.
  public static func window(of app: AXUIElement) -> AXUIElement? {
    element(app, kAXFocusedWindowAttribute) ?? element(app, kAXMainWindowAttribute)
      ?? elements(app, kAXWindowsAttribute, limit: 1).first
  }

  public static func pid(_ element: AXUIElement) -> pid_t? {
    var pid: pid_t = 0
    return AXUIElementGetPid(element, &pid) == .success ? pid : nil
  }
}

extension AXRead {
  /// A secure text field, however the app says so: its role, its subrole, or (some web views) its role description.
  public static func isSecure(role: String?, subrole: String?, roleDescription: String? = nil) -> Bool {
    role == "AXSecureTextField" || subrole == "AXSecureTextField"
      || (roleDescription?.lowercased().contains("secure text field") ?? false)
  }
}
