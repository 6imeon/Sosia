import AppKit
import SwiftUI

/// The island's state, owned by `Overlay` and read by the SwiftUI view.
@Observable
final class IslandModel {
  var phase: OverlayPhase = .idle
  var step: String?
  /// Words under the state; nil hides them.
  var caption: String?
  var onStop: () -> Void = {}
}

/// Plan 01's plain island: a pill with a state dot, the state word (or the current step) and a Stop button, and
/// from plan 05 a caption under them.
/// Plan 07 replaces it with the Edge look.
struct IslandView: View {
  let model: IslandModel

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      row
      if let caption = model.caption {
        // The latest words matter most, so a long caption keeps its end.
        Text(caption)
          .font(.system(size: 12))
          .foregroundStyle(.white.opacity(0.85))
          .lineLimit(2)
          .truncationMode(.head)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .padding(.horizontal, 14)
    .padding(.vertical, model.caption == nil ? 0 : 10)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.black.opacity(0.82)))
  }

  private var row: some View {
    HStack(spacing: 10) {
      Circle()
        .fill(color(for: model.phase))
        .frame(width: 10, height: 10)
        .accessibilityHidden(true)
      Text(model.step ?? model.phase.word)
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white)
        .lineLimit(1)
        .truncationMode(.tail)
      Spacer(minLength: 8)
      Button(action: model.onStop) {
        Text("Stop")
          .font(.system(size: 12, weight: .semibold))
          .padding(.horizontal, 10)
          .padding(.vertical, 4)
          .background(Capsule().fill(.white.opacity(0.18)))
          .foregroundStyle(.white)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Stop Sosia")
    }
  }

  private func color(for phase: OverlayPhase) -> Color {
    switch phase {
    case .idle: .gray
    case .listening: Color(red: 0.55, green: 0.75, blue: 1.0)
    case .hearing: Color(red: 0.35, green: 0.85, blue: 0.65)
    case .working: Color(red: 1.0, green: 0.78, blue: 0.35)
    case .speaking: Color(red: 0.75, green: 0.6, blue: 1.0)
    case .waiting: Color(red: 1.0, green: 0.5, blue: 0.45)
    }
  }
}

/// Lets the first click on the non-activating island act straight away.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
