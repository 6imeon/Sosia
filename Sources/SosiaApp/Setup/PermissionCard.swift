import AppKit
import Overlay
import SwiftUI

/// The card beside System Settings while Sosia takes the owner through its permissions (plan 79).
struct PermissionCard: View {
  let walk: PermissionWalk
  let colour: OrbColour
  let restart: () -> Void
  @Environment(\.colorScheme) private var scheme

  static let width: CGFloat = 320

  var body: some View {
    let look = WindowLook(colour, dark: scheme == .dark)
    let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
    VStack(alignment: .leading, spacing: 14) {
      Text("What Sosia needs").font(.system(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
      VStack(alignment: .leading, spacing: 12) {
        ForEach(walk.listed, id: \.self) { line($0, look) }
      }
      HStack {
        Button("Later") { walk.later() }
        Spacer()
        switch walk.current {
        case nil: Button("Start") { walk.start() }.buttonStyle(.borderedProminent)
        case .screenRecording, .inputMonitoring: Button("Restart Sosia", action: restart)
        case .accessibility, .microphone: Button("Open it again") { walk.start() }
        }
      }
    }
    .padding(18)
    .frame(width: Self.width, alignment: .leading)
    .foregroundStyle(look.ink)
    .tint(look.fill)
    .background(shape.fill(look.window))
    .overlay(shape.strokeBorder(look.line, lineWidth: 1))
  }

  private func line(_ kind: PermissionKind, _ look: WindowLook) -> some View {
    let (given, now) = (walk.given.contains(kind), walk.current == kind)
    return HStack(alignment: .firstTextBaseline, spacing: 10) {
      Image(systemName: given ? "checkmark.circle.fill" : now ? "arrow.right.circle.fill" : "circle")
        .foregroundStyle(given ? look.done : now ? look.accent : look.ink2)
      VStack(alignment: .leading, spacing: 3) {
        Text(kind.title).font(.system(size: 13, weight: now ? .semibold : .medium))
        if now, !given {
          Text(Self.words(kind)).font(.system(size: 12)).foregroundStyle(look.ink2)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityValue(given ? "Allowed" : now ? "Now" : "Still to do")
  }

  static func words(_ kind: PermissionKind) -> String {
    switch kind {
    case .microphone: "Click Allow. If macOS doesn't ask, turn on Sosia in the list."
    case .accessibility: "Turn on Sosia in the list. If macOS asks first, choose Open System Settings."
    case .inputMonitoring: "Turn on Sosia in the list. If nothing happens then, press Restart Sosia below."
    case .screenRecording:
      "Turn on Sosia in the list, then choose Quit & Reopen. If macOS doesn't offer it, press Restart Sosia below."
    }
  }
}

/// Holds the card on screen, above System Settings, without taking the keyboard.
final class PermissionPanel {
  private var panel: NSPanel?

  func show(_ walk: PermissionWalk, colour: OrbColour) {
    guard panel == nil else { return }
    let card = PermissionCard(walk: walk, colour: colour, restart: { Restart.now() })
    let view = FirstMouseHostingView(
      rootView: card.fixedSize().onGeometryChange(for: CGSize.self, of: \.size) { [weak self] in self?.fit($0) })
    let panel = NSPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.contentView = view
    panel.level = .floating
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = true
    panel.hidesOnDeactivate = false
    panel.isMovableByWindowBackground = true
    panel.isReleasedWhenClosed = false
    panel.setContentSize(view.fittingSize)
    if let room = NSScreen.main?.visibleFrame {
      // The right edge, a little above the middle: System Settings opens nearer the centre.
      let size = panel.frame.size
      panel.setFrameOrigin(CGPoint(x: room.maxX - size.width - 24, y: room.midY - size.height / 2 + 60))
    }
    panel.orderFrontRegardless()
    self.panel = panel
  }

  /// The card's words change with each step: its top stays where it is.
  private func fit(_ size: CGSize) {
    guard let panel, panel.frame.size != size else { return }
    let top = panel.frame.maxY
    panel.setFrame(
      CGRect(x: panel.frame.minX, y: top - size.height, width: size.width, height: size.height), display: true)
    panel.invalidateShadow()
  }

  func hide() {
    panel?.close()
    panel = nil
  }
}
