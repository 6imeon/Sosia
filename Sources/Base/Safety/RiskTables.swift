// The safety rules' data (docs/research/eyes-hands-safety.md §7.2), kept apart from the code so it is easy to read
// and extend. Words are matched whole and case-insensitively against every name a target has.

public enum RiskTables {
  /// Labels that mean an irreversible step the owner's settings may let through, by kind (plan 23). Words, and
  /// phrases as lower-case words with spaces.
  public static let byKind: [ApprovalKind: Set<String>] = [
    .messages: ["send"],
    .posting: ["post", "publish", "tweet", "share", "submit", "comment"],
    .deleting: [
      "delete", "remove", "erase", "trash", "discard", "overwrite", "replace", "reset", "move to bin",
      "move to trash", "empty bin", "empty trash", "dont save", "clear all",
    ],
    .agreeing: ["confirm", "approve", "accept", "agree", "turn on", "turn off"],
    .closing: ["log out", "sign out", "force quit"],
  ]

  /// Labels that mean an irreversible step that always asks: money, installs, permissions and the whole Mac.
  public static let alwaysAsk: Set<String> = [
    "pay", "buy", "purchase", "checkout", "subscribe", "donate", "transfer", "tip", "book", "place order",
    "order now", "check out", "send money", "cancel subscription", "close account", "unsubscribe", "deactivate",
    "install", "uninstall", "update now", "allow", "grant", "always allow", "revoke", "restart", "shut down",
  ]

  /// One-word risky labels.
  public static let words: Set<String> = allLabels.filter { !$0.contains(" ") }

  /// Several-word risky labels, as lower-case word sequences.
  public static let phrases: [[String]] = allLabels.filter { $0.contains(" ") }.sorted()
    .map { $0.split(separator: " ").map(String.init) }

  private static let allLabels: Set<String> = alwaysAsk.union(byKind.values.joined())

  /// The kind of step a risky label is; nil when it always asks.
  public static func kind(of label: String) -> ApprovalKind? {
    byKind.first { $0.value.contains(label) }?.key
  }

  /// Shortcuts that send, delete or quit: the confirm row's button, and the kind (nil: always asks).
  public static let keys: [KeyChord: (button: String, kind: ApprovalKind?)] = [
    KeyChord("return", [.cmd]): ("Send", .messages),
    KeyChord("d", [.cmd, .shift]): ("Send", .messages),
    KeyChord("delete", [.cmd]): ("Delete", .deleting),
    KeyChord("delete", [.cmd, .shift]): ("Empty Bin", .deleting),
    KeyChord("delete", [.cmd, .alt, .shift]): ("Empty Bin", .deleting),
    KeyChord("q", [.cmd]): ("Quit", .closing),
    // Logs out of the Mac, not one app.
    KeyChord("q", [.cmd, .shift]): ("Log Out", nil),
    KeyChord("escape", [.cmd, .alt]): ("Force Quit", .closing),
  ]

  /// Apps where Return in the message field sends.
  public static let returnSends: Set<String> = [
    "com.apple.MobileSMS", "net.whatsapp.WhatsApp", "desktop.WhatsApp", "com.tinyspeck.slackmacgap",
    "com.hnc.Discord", "com.microsoft.teams2", "com.microsoft.teams", "ru.keepcoder.Telegram",
    "org.telegram.desktop", "org.whispersystems.signal-desktop",
  ]

  /// Web browsers: Return in a page's text field may submit its form.
  public static let browsers: Set<String> = [
    "com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.google.Chrome", "com.google.Chrome.beta",
    "com.google.Chrome.canary", "org.chromium.Chromium", "company.thebrowser.Browser", "org.mozilla.firefox",
    "com.microsoft.edgemac", "com.brave.Browser", "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
    "com.kagi.kagimacOS", "app.zen-browser.zen",
  ]

  /// Apps where Return runs a command.
  public static let terminals: Set<String> = [
    "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable",
    "net.kovidgoyal.kitty", "io.alacritty",
  ]

  /// Apps with a terminal panel; Return confirms when the focused element's label says terminal.
  public static let terminalPanels: Set<String> = ["com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92"]

  /// System Settings: any change confirms.
  public static let settingsApps: Set<String> = ["com.apple.systempreferences", "com.apple.Settings"]

  /// Roles that hold a setting's state in System Settings.
  public static let settingRoles: Set<String> = [
    "AXCheckBox", "AXSwitch", "AXRadioButton", "AXSlider", "AXPopUpButton", "AXIncrementor", "AXComboBox",
    "AXTextField", "AXMenuItem", "AXMenuButton", "AXDisclosureTriangle",
  ]

  /// URL schemes opened without asking.
  public static let safeSchemes: Set<String> = ["https", "http", "mailto"]

  /// File types that run or install something: opening one is blocked.
  public static let runnableExtensions: Set<String> = [
    "app", "pkg", "mpkg", "command", "sh", "dmg", "tool", "scpt", "workflow", "terminal",
  ]

  /// Field labels that ask for a one-time code or card security number.
  public static let codeFieldWords: Set<String> = [
    "code", "otp", "cvv", "cvc", "csc", "pin", "passcode", "2fa", "verification",
  ]
}

/// Apps never read, captured or acted in (SPEC §8.1): password managers, plus the user's own list.
public enum Exclusions {
  public static let defaults: Set<String> = [
    "com.apple.Passwords", "com.apple.keychainaccess", "com.1password.1password", "com.agilebits.onepassword7",
    "com.bitwarden.desktop", "org.keepassxc.keepassxc", "com.dashlane.dashlanephonefinal", "com.lastpass.LastPass",
  ]

  public static func all(adding user: [String]) -> Set<String> {
    defaults.union(user.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
  }
}
