import CoreGraphics

// The value types everything outside `AXService` sees (docs/research/eyes-hands-safety.md "Key types"). An
// `AXUIElement` never leaves the service; these do.

/// A snapshot element's id, `e12` to the model. Ids keep counting up across snapshots while Sosia is awake, so an
/// id from an old snapshot can be told from a new one.
public struct ElementID: Hashable, Sendable, Comparable, CustomStringConvertible {
  public let index: Int

  public init(_ index: Int) {
    self.index = index
  }

  /// Parses `e12`.
  public init?(parsing text: String) {
    guard text.first == "e", let index = Int(text.dropFirst()), index > 0, text.count <= 9 else { return nil }
    self.index = index
  }

  public var description: String { "e\(index)" }
  public static func < (a: ElementID, b: ElementID) -> Bool { a.index < b.index }
}

public struct UIFlags: OptionSet, Sendable, Hashable {
  public let rawValue: UInt8
  public init(rawValue: UInt8) { self.rawValue = rawValue }

  public static let focused = UIFlags(rawValue: 1 << 0)
  public static let selected = UIFlags(rawValue: 1 << 1)
  public static let disabled = UIFlags(rawValue: 1 << 2)
  public static let expanded = UIFlags(rawValue: 1 << 3)
  /// A secure text field: its value is never read, and nothing is typed into it.
  public static let secure = UIFlags(rawValue: 1 << 4)
  /// The safety rules would ask before acting on it.
  public static let risk = UIFlags(rawValue: 1 << 5)
}

/// One element as read, before it is shortened for the model.
public struct UINode: Sendable, Equatable {
  public var id: ElementID
  /// The raw roles, such as `AXButton` and `AXSecureTextField`.
  public var axRole: String
  public var axSubrole: String?
  /// First non-empty of title, description, placeholder, help, or the title element's value.
  public var label: String?
  /// Strings and numbers only; never a secure field's.
  public var value: String?
  public var identifier: String?
  /// Quartz global points.
  public var frame: CGRect?
  public var flags: UIFlags
  public var depth: Int
  /// Extra facts for the line, such as `rows=1834 shown=14`.
  public var note: String?

  public init(
    id: ElementID, axRole: String, axSubrole: String? = nil, label: String? = nil, value: String? = nil,
    identifier: String? = nil, frame: CGRect? = nil, flags: UIFlags = [], depth: Int = 0, note: String? = nil
  ) {
    self.id = id
    self.axRole = axRole
    self.axSubrole = axSubrole
    self.label = label
    self.value = value
    self.identifier = identifier
    self.frame = frame
    self.flags = flags
    self.depth = depth
    self.note = note
  }

  public var isSecure: Bool { flags.contains(.secure) }
}

/// The app a snapshot or an action is about.
public struct AppInfo: Sendable, Equatable {
  public var pid: pid_t
  public var bundleID: String?
  public var name: String

  public init(pid: pid_t, bundleID: String?, name: String) {
    self.pid = pid
    self.bundleID = bundleID
    self.name = name
  }
}
