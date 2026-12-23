/// The settings window's tabs (plan 46), in order.
enum SettingsPlace: String, CaseIterable, Identifiable {
  case voice, look, approvals, working, model, guides, mac

  var id: Self { self }

  var title: String {
    switch self {
    case .voice: "Voice"
    case .look: "Look"
    case .approvals: "Approvals"
    case .working: "Working"
    case .model: "Model"
    case .guides: "Guides"
    case .mac: "This Mac"
    }
  }

  var symbol: String {
    switch self {
    case .voice: "waveform"
    case .look: "paintpalette"
    case .approvals: "return"
    case .working: "cursorarrow"
    case .model: "cpu"
    case .guides: "book"
    case .mac: "laptopcomputer"
    }
  }
}
