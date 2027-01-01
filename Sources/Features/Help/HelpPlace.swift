/// Where something of Sosia's is, for "where is it?" and "show me" (plan 95).
nonisolated enum HelpPlace: Equatable, Sendable {
  /// A tab of Settings, and the row or the group of rows there. Neither: the tab itself.
  case settings(SettingsPlace, SettingSpot? = nil)
  /// The Connectors window, at a service or at the home.
  case connectors(String? = nil)

  /// As it is said: the way there, by the names on screen.
  var words: String {
    switch self {
    case .settings(let tab, let spot):
      (["Settings (from Sosia's menu-bar icon)", "\(tab.title) tab"] + [spot?.name].compactMap(\.self))
        .joined(separator: ", ")
    case .connectors(let name):
      (["the Connectors window (from Sosia's menu-bar icon, under More)"] + [name].compactMap(\.self)).joined(
        separator: ", ")
    }
  }
}
