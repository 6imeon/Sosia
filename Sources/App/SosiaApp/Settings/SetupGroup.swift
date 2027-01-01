import AppKit
import Overlay
import SwiftUI

/// "Get Sosia ready", first in This Mac until it is all done (plan 78): the right folder, hearing and the voice, a model.
struct SetupGroup: View {
  let model: SettingsModel
  let speech: SpeechSetup
  let look: WindowLook

  var body: some View {
    SettingsGroup(look, title: "Get Sosia ready") {
      if !model.isAtHome {
        SettingsRow(
          "Move Sosia to Applications", look,
          detail: "Quit, drag Sosia into your Applications folder, and open it from there.", isProblem: true
        ) {
          Button("Quit") { NSApp.terminate(nil) }
        }
      }
      SettingsRow(
        "Hearing and voice", look, detail: speech.problem ?? Self.words(speech), isProblem: speech.problem != nil
      ) {
        switch speech.stage {
        case .checking: ProgressView().controlSize(.small)
        case .needed:
          Button(speech.done > 0 ? "Carry on" : "Download") { speech.start() }.buttonStyle(.borderedProminent)
        case .fetching:
          HStack(spacing: 10) {
            ProgressView(value: Double(speech.done), total: Double(max(speech.total, 1))).frame(width: 120)
              .accessibilityLabel("Download")
            Button("Stop") { speech.stop() }
          }
        case .ready: ReadyMark(look: look)
        }
      }
      if let row = model.chosenRow {
        SettingsRow(row.isReady ? row.name : "A model to think with", look, detail: model.detail(of: row)) {
          switch row.need {
          case nil where row.isReady: ReadyMark(look: look)
          case .key, nil: Button("Set up") { model.place = .model }
          case .install, .signIn: PlanButtons(model: model, row: row, isMain: true)
          }
        }
        // For one that needs a key, "Set up" goes there already.
        if !row.isReady, row.need != .key, !model.isSeeingToAPlan {
          SettingsRow("Or use another", look, detail: "Another plan, an API key, or a model on this Mac.") {
            Button("Choose") { model.place = .model }
          }
        }
      }
    }
  }

  static func words(_ speech: SpeechSetup) -> String {
    let all = Int64(speech.total).formatted(.byteCount(style: .file))
    let done = Int64(speech.done).formatted(.byteCount(style: .file))
    return switch speech.stage {
    case .checking: "Looking at what is here."
    case .needed where speech.done > 0: "\(done) of \(all) is here."
    case .needed: "Speech stays on your Mac, so it needs \(all), once."
    case .fetching where speech.done >= speech.total: "Putting it in place."
    case .fetching: "\(done) of \(all)"
    case .ready: "Sosia can hear you and speak."
    }
  }
}

private struct ReadyMark: View {
  let look: WindowLook

  var body: some View {
    Label {
      Text("Ready").foregroundStyle(look.ink2)
    } icon: {
      Image(systemName: "checkmark").foregroundStyle(look.done)
    }
    .font(.system(size: 12.5))
  }
}
