import Overlay
import SwiftUI

// The pieces every settings tab is made of (plan 46).

/// One row of Settings, or a group of them, by its title: what "show me" puts a ring round (plan 95).
nonisolated enum SettingSpot: Equatable, Hashable, Sendable {
  case row(String)
  case group(String)

  var name: String {
    switch self {
    case .row(let name), .group(let name): name
    }
  }
}

private struct RingedSpot: EnvironmentKey {
  static let defaultValue: SettingSpot? = nil
}

extension EnvironmentValues {
  /// What Sosia is pointing at in this window. Spelt out: `@Entry`'s plugin ships only with Xcode.
  var ringedSpot: SettingSpot? {
    get { self[RingedSpot.self] }
    set { self[RingedSpot.self] = newValue }
  }
}

/// The ring of light round the one Sosia points at. It breathes, or stands still with Reduce Motion.
struct SpotRing: ViewModifier {
  let spot: SettingSpot?
  let look: WindowLook
  @Environment(\.ringedSpot) private var ringed
  @Environment(\.accessibilityReduceMotion) private var still

  /// For bringing it into view: only the ringed one has it.
  static let anchor = "ringed"

  private var isGroup: Bool { if case .group = spot { true } else { false } }

  func body(content: Content) -> some View {
    let isRinged = spot != nil && spot == ringed
    content.overlay {
      if isRinged {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        shape.fill(look.accent.opacity(0.10))
          .overlay(shape.strokeBorder(look.accent, lineWidth: 2.5))
          .shadow(color: look.accent.opacity(0.7), radius: 7)
          .phaseAnimator(still ? [1.0] : [1.0, 0.45]) { ring, light in
            ring.opacity(light)
          } animation: { _ in
            .easeInOut(duration: 0.8)
          }
          // Inside a row, which its card cuts off; outside a group, clear of its words.
          .padding(isGroup ? -8 : 3)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
          .id(Self.anchor)
      }
    }
  }
}

/// Rows in one card, with a line between them, and quieter words under it.
struct SettingsGroup<Content: View>: View {
  let look: WindowLook
  let title: String?
  let note: String?
  let content: Content

  init(_ look: WindowLook, title: String? = nil, note: String? = nil, @ViewBuilder content: () -> Content) {
    (self.look, self.title, self.note, self.content) = (look, title, note, content())
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    VStack(alignment: .leading, spacing: 8) {
      if let title {
        SettingsHeading(title)
      }
      VStack(spacing: 0) {
        Group(subviews: content) { rows in
          ForEach(rows) { row in
            if row.id != rows.first?.id { Hairline(look: look) }
            row
          }
        }
      }
      .background(shape.fill(look.card))
      .clipShape(shape)
      .overlay(shape.strokeBorder(look.line, lineWidth: 1))
      if let note { SettingsNote(note, look) }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .modifier(SpotRing(spot: title.map(SettingSpot.group), look: look))
  }
}

struct SettingsHeading: View {
  let words: String

  init(_ words: String) { self.words = words }

  var body: some View {
    Text(words).font(.system(size: 13, weight: .semibold)).padding(.leading, 3).accessibilityAddTraits(.isHeader)
  }
}

struct Hairline: View {
  let look: WindowLook

  var body: some View { Rectangle().fill(look.line).frame(height: 1) }
}

struct SettingsNote: View {
  let words: String
  let look: WindowLook

  init(_ words: String, _ look: WindowLook) { (self.words, self.look) = (words, look) }

  var body: some View {
    Text(words)
      .font(.system(size: 12))
      .foregroundStyle(look.ink2)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, 4)
  }
}

/// A setting's name, a few words on what it does, and its control.
struct SettingsRow<Control: View>: View {
  let title: String
  let detail: String?
  let look: WindowLook
  /// `detail` is a problem to put right.
  let isProblem: Bool
  let control: Control

  init(
    _ title: String, _ look: WindowLook, detail: String? = nil, isProblem: Bool = false,
    @ViewBuilder control: () -> Control
  ) {
    (self.title, self.look, self.detail, self.isProblem, self.control) = (title, look, detail, isProblem, control())
  }

  var body: some View {
    HStack(spacing: 14) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.system(size: 13, weight: .medium))
        if let detail {
          Text(detail).font(.system(size: 12)).foregroundStyle(isProblem ? look.warning : look.ink2)
        }
      }
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
      control.layoutPriority(1)
    }
    .padding(.horizontal, 15)
    .padding(.vertical, 10)
    .frame(minHeight: 46)
    .modifier(SpotRing(spot: .row(title), look: look))
  }
}

/// A button that opens a web page, looking like every other button here.
struct PageButton: View {
  private let title: String
  private let page: URL
  @Environment(\.openURL) private var open

  init(_ title: String, page: URL) { (self.title, self.page) = (title, page) }

  var body: some View {
    Button(title) { open(page) }.accessibilityAddTraits(.isLink)
  }
}

/// The round mark of one choice in a list.
struct ChoiceMark: View {
  let chosen: Bool
  let look: WindowLook

  var body: some View {
    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
      .font(.system(size: 18))
      .symbolRenderingMode(.palette)
      .foregroundStyle(chosen ? look.onFill : look.ink2.opacity(0.6), look.fill)
  }
}

/// A switch with its words.
struct SettingsSwitch: View {
  let title: String
  let detail: String?
  let look: WindowLook
  @Binding var isOn: Bool

  init(_ title: String, _ look: WindowLook, detail: String? = nil, isOn: Binding<Bool>) {
    (self.title, self.look, self.detail) = (title, look, detail)
    _isOn = isOn
  }

  var body: some View {
    SettingsRow(title, look, detail: detail) {
      Toggle(title, isOn: $isOn).toggleStyle(.switch).labelsHidden().controlSize(.small)
    }
  }
}

/// A choice from a list, as a menu or, for two or three, side by side.
struct SettingsPicker<Value: Hashable>: View {
  let title: String
  let choices: [(value: Value, name: String)]
  let segmented: Bool
  @Binding var selection: Value

  init(_ title: String, selection: Binding<Value>, segmented: Bool = false, choices: [(value: Value, name: String)]) {
    (self.title, self.choices, self.segmented) = (title, choices, segmented)
    _selection = selection
  }

  var body: some View {
    let picker = Picker(title, selection: $selection) {
      ForEach(choices, id: \.value) { Text($0.name).tag($0.value) }
    }
    .labelsHidden()
    .fixedSize()
    if segmented { picker.pickerStyle(.segmented) } else { picker.pickerStyle(.menu) }
  }
}

/// A text field's look: filled, so it shows on a card by day and night.
struct SettingsFieldStyle: ViewModifier {
  let look: WindowLook
  let width: CGFloat

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
    content
      .textFieldStyle(.plain)
      .labelsHidden()
      .padding(.horizontal, 9)
      .frame(width: width, height: 27)
      .background(shape.fill(look.hover))
      .overlay(shape.strokeBorder(look.line, lineWidth: 1))
  }
}

/// Small keys in a row, as printed on them.
struct KeyCaps: View {
  let caps: [String]
  let look: WindowLook

  var body: some View {
    HStack(spacing: 4) {
      ForEach(Array(caps.enumerated()), id: \.offset) { _, cap in
        Text(cap)
          .font(.system(size: 12.5, weight: .semibold))
          .padding(.horizontal, 8)
          .frame(minWidth: 27, minHeight: 26)
          .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(look.hover))
          .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(look.line, lineWidth: 1))
      }
    }
    .accessibilityElement(children: .combine)
  }
}

/// Short labels that wrap onto as many lines as they need.
struct Wrap: Layout {
  private let spacing: CGFloat = 6

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let rows = place(subviews, in: proposal.width ?? .infinity)
    return CGSize(width: proposal.width ?? rows.width, height: rows.height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for (view, point) in zip(subviews, place(subviews, in: bounds.width).points) {
      view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
    }
  }

  private func place(_ subviews: Subviews, in width: CGFloat) -> (points: [CGPoint], width: CGFloat, height: CGFloat) {
    var points: [CGPoint] = []
    var (x, y, line, widest) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
    for view in subviews {
      let size = view.sizeThatFits(.unspecified)
      if x > 0, x + size.width > width {
        x = 0
        y += line + spacing
        line = 0
      }
      points.append(CGPoint(x: x, y: y))
      x += size.width + spacing
      line = max(line, size.height)
      widest = max(widest, x - spacing)
    }
    return (points, widest, y + line)
  }
}
