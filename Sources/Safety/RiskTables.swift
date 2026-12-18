// The safety rules' data (docs/research/eyes-hands-safety.md §7.2), kept apart from the code so it is easy to read
// and extend. Words are matched whole and case-insensitively against every name a target has.

public enum RiskTables {
  /// One-word labels that mean an irreversible step.
  public static let words: Set<String> = [
    // Sending and posting.
    "send", "post", "publish", "tweet", "share", "submit", "comment",
    // Deleting.
    "delete", "remove", "erase", "trash", "discard", "overwrite", "replace", "reset", "revoke",
    // Money.
    "pay", "buy", "purchase", "checkout", "subscribe", "donate", "transfer", "tip", "book",
    // Agreeing.
    "confirm", "approve", "accept", "agree", "allow", "grant",
    // The system.
    "install", "uninstall", "restart", "deactivate", "unsubscribe",
  ]

  /// Several-word labels, as lower-case word sequences.
  public static let phrases: [[String]] = [
    ["move", "to", "bin"], ["move", "to", "trash"], ["empty", "bin"], ["empty", "trash"], ["dont", "save"],
    ["clear", "all"], ["place", "order"], ["order", "now"], ["check", "out"], ["send", "money"],
    ["update", "now"], ["shut", "down"], ["log", "out"], ["sign", "out"], ["force", "quit"],
    ["cancel", "subscription"], ["close", "account"], ["always", "allow"], ["turn", "on"], ["turn", "off"],
  ]

  /// Shortcuts that send, delete or quit.
  public static let keys: [KeyChord: String] = [
    KeyChord("return", [.cmd]): "Send",
    KeyChord("d", [.cmd, .shift]): "Send",
    KeyChord("delete", [.cmd]): "Delete",
    KeyChord("delete", [.cmd, .shift]): "Empty Bin",
    KeyChord("delete", [.cmd, .alt, .shift]): "Empty Bin",
    KeyChord("q", [.cmd]): "Quit",
    KeyChord("q", [.cmd, .shift]): "Log Out",
    KeyChord("escape", [.cmd, .alt]): "Force Quit",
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
