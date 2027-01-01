// What the safety gate is shown before anything acts (docs/research/eyes-hands-safety.md §7, "Key types"). Plain
// values: the gate does no I/O, so it can be tested with tables.

/// Where the reason for a step came from: the user's words, or text on the screen (SPEC §11).
public enum Provenance: String, Sendable, Codable, CaseIterable {
  case user
  case screen
}

/// What the step does.
public enum ActionKind: Sendable, Equatable {
  /// An accessibility action on an element: `press`, `confirm`, `pick`, `select`, `expand`, `collapse`,
  /// `show_menu`, `focus`, `raise`, `increment`, `decrement` or `cancel`.
  case element(verb: String)
  case setValue(String)
  /// A menu bar item by path, such as File → Save.
  case menu(path: [String])
  /// A synthetic click at an element or a point.
  case click(count: Int, button: String)
  /// A drag from the target onto `to`, the element under the drop point.
  case drag(to: TargetFacts)
  case type(String)
  case key(KeyChord)
  /// Keys pressed one after another in one step, such as a game's moves (plan 16). Judged key by key.
  case keys([KeyChord])
  case open(app: String?, url: String?)
  case scroll
  /// Play, pause, skip or read a music app's player through its own commands, which never toggle (plan 14).
  /// `start` is what to play: a Spotify URI or a Music playlist's name.
  case media(action: String, start: String? = nil)
  /// Boxes, labels and arrows drawn in a whiteboard app (Excalidraw, draw.io) by paste, clicks and keys, all undone
  /// with ⌘Z (plan 20). `labels` is every label the step writes, checked as typed text is.
  case diagram(labels: String)

  /// Verbs that set something off, as a click does. `show_menu`, `expand` and `collapse` fall back to a press when
  /// the element doesn't take them, so they count too.
  static let activating: Set<String> = ["press", "confirm", "pick", "show_menu", "expand", "collapse"]
  /// Verbs that change a setting's state.
  static let changing: Set<String> = [
    "press", "confirm", "pick", "show_menu", "increment", "decrement", "select", "expand", "collapse",
  ]

  /// Whether the step sets something off: an activating verb or a click.
  var activates: Bool {
    switch self {
    case .element(let verb): Self.activating.contains(verb)
    case .click: true
    default: false
    }
  }
}

/// Facts about the element acted on. For typing and keys, that is the focused element (or the one typed into).
public struct TargetFacts: Sendable, Equatable {
  public var bundleID: String?
  public var appName: String?
  /// Raw roles: `AXButton`, `AXSecureTextField`.
  public var role: String?
  public var subrole: String?
  public var label: String?
  public var identifier: String?
  /// Everything else that names the element: its other title, description, help and placeholder, a static text's
  /// value, and the labels of the control it sits in. Checked for risky words with the label.
  public var extraLabels: [String]
  public var isSecure: Bool
  /// The element belongs to Sosia (its overlay or confirm panel): never acted on.
  public var isOwnApp: Bool
  /// The label of the focused window's default button, which Return presses.
  public var defaultButtonLabel: String?
  /// The point is on the drawing of a whiteboard Sosia knows (Excalidraw, draw.io), not on one of its controls: a
  /// click or drag there only draws, and ⌘Z takes it back.
  public var onWhiteboardCanvas: Bool

  public init(
    bundleID: String? = nil, appName: String? = nil, role: String? = nil, subrole: String? = nil,
    label: String? = nil, identifier: String? = nil, extraLabels: [String] = [], isSecure: Bool = false,
    isOwnApp: Bool = false, defaultButtonLabel: String? = nil, onWhiteboardCanvas: Bool = false
  ) {
    self.bundleID = bundleID
    self.appName = appName
    self.role = role
    self.subrole = subrole
    self.label = label
    self.identifier = identifier
    self.extraLabels = extraLabels
    self.isSecure = isSecure
    self.isOwnApp = isOwnApp
    self.defaultButtonLabel = defaultButtonLabel
    self.onWhiteboardCanvas = onWhiteboardCanvas
  }

  public var isTextEntry: Bool {
    ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role ?? "") || subrole == "AXSearchField"
  }

  /// The label, the identifier and the other names, for word checks.
  public var names: [String] { [label, identifier].compactMap { $0 } + extraLabels }
}

public struct ProposedAction: Sendable, Equatable {
  public var kind: ActionKind
  public var target: TargetFacts
  public var because: Provenance

  public init(_ kind: ActionKind, target: TargetFacts = TargetFacts(), because: Provenance) {
    self.kind = kind
    self.target = target
    self.because = because
  }
}

/// The state the rules need beyond the action.
public struct SafetyContext: Sendable, Equatable {
  /// Secure Event Input is on: a password field somewhere has the keyboard.
  public var secureInputOn: Bool
  /// Bundle ids never read or acted in.
  public var excluded: Set<String>
  /// Everything the user has said this conversation, for the provenance backstop.
  public var userWords: String
  /// The text of this session's snapshots, newest last.
  public var screenText: String
  /// False while early start is still guessing at the turn (SPEC §9.1): only looking is allowed.
  public var turnConfirmed: Bool
  /// Which kinds of step the owner lets through (plan 23). Strict unless the caller knows the owner's choice.
  public var approvals: Approvals
  /// What the user said in this turn and the one before: "Ask when risky" lets a kind through when these ask for
  /// it.
  public var recentWords: String
  /// The step is a background task's, in an app whose AI it works with (plan 30): approving what that AI asks is a
  /// kind of its own.
  public var otherAI: Bool
  /// The task's last step typed into this app, so Return now sends what it typed rather than approving a prompt.
  public var typedJustBefore: Bool
  /// The words of the owner's "never without asking" lines (plan 68), such as Finance.
  public var never: [String]
  /// What else names what the step touches, for those words only: its window, its document, the rows that are selected,
  /// and the texts in and around its control.
  public var around: [String]
  /// Not all of `around` could be read in time.
  public var aroundCut = false

  public init(
    secureInputOn: Bool = false, excluded: Set<String> = Exclusions.defaults, userWords: String = "",
    screenText: String = "", turnConfirmed: Bool = true, approvals: Approvals = .strict, recentWords: String = "",
    otherAI: Bool = false, typedJustBefore: Bool = false, never: [String] = [], around: [String] = []
  ) {
    self.never = never
    self.around = around
    self.otherAI = otherAI
    self.typedJustBefore = typedJustBefore
    self.secureInputOn = secureInputOn
    self.excluded = excluded
    self.userWords = userWords
    self.screenText = screenText
    self.turnConfirmed = turnConfirmed
    self.approvals = approvals
    self.recentWords = recentWords
  }

  /// Whether a step of this kind asks first. A step with no kind always does.
  public func asks(_ kind: ApprovalKind?) -> Bool {
    guard let kind else { return true }
    return !approvals.letsThrough(kind, words: recentWords)
  }

  /// Whether a step that is several kinds at once asks: it does if any one of them would.
  public func asks(_ kinds: [ApprovalKind?]) -> Bool {
    kinds.contains { asks($0) }
  }
}

public enum RiskVerdict: Sendable, Equatable {
  case allow
  /// Stop and wait for Return. `summary` is shown beside the control; `button` names the key's action ("Send").
  case confirm(summary: String, button: String, reason: String)
  /// Never done: the model is told to hand the step to the user.
  case block(reason: String)

  public var name: String {
    switch self {
    case .allow: "allow"
    case .confirm: "confirm"
    case .block: "block"
    }
  }
}
