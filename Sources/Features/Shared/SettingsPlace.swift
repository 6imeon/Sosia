/// The settings window's tabs (plan 46), in order.
nonisolated enum SettingsPlace: String, CaseIterable, Identifiable {
  case voice, look, widgets, approvals, working, model, guides, mac

  var id: Self { self }

  var title: String {
    switch self {
    case .voice: "Voice"
    case .look: "Look"
    case .widgets: "Widgets"
    case .approvals: "Approvals"
    case .working: "Working"
    case .model: "Model"
    case .guides: "Memory"
    case .mac: "This Mac"
    }
  }

  var symbol: String {
    switch self {
    case .voice: "waveform"
    case .look: "paintpalette"
    case .widgets: "rectangle.3.group"
    case .approvals: "return"
    case .working: "cursorarrow"
    case .model: "cpu"
    case .guides: "book"
    case .mac: "laptopcomputer"
    }
  }
}
