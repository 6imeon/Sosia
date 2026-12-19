import SwiftUI

/// The model's checklist for the task under way, as the overlay shows it (docs/plan/17-steer-and-checklist.md):
/// the island's state line names the item being worked on, and the transcript box lists them all. Holds what the
/// user asked for: never log it.
nonisolated public struct TaskList: Sendable, Equatable {
  public enum Mark: Sendable, Equatable {
    case todo
    /// Being worked on.
    case now
    case done
    case skipped
  }

  public struct Item: Sendable, Equatable {
    public var text: String
    public var mark: Mark

    public init(text: String, mark: Mark) {
      self.text = text
      self.mark = mark
    }
  }

  public var items: [Item]
  /// "2/5", or nil once every item is done or skipped.
  public var progress: String?

  public init(items: [Item], progress: String?) {
    self.items = items
    self.progress = progress
  }

  /// The item being worked on.
  public var current: String? { items.first { $0.mark == .now }?.text }

  /// The island's state line while working: "2/5 · Write the subject". The tag goes first, so a long item loses
  /// its last words, never the tag.
  var label: String? {
    guard let progress, let current else { return nil }
    return "\(progress) · \(current)"
  }
}

/// The list in the transcript box: a tick for done, a dot for the current item, struck through when skipped.
struct TaskListView: View {
  let list: TaskList
  let theme: Theme

  /// One row's height, and the gap between rows.
  static let rowHeight: CGFloat = 17
  static let spacing: CGFloat = 3

  /// The rows' height for this many items, without the pill's padding.
  static func height(items: Int) -> CGFloat {
    let rows = CGFloat(max(items, 0))
    return rows * rowHeight + max(rows - 1, 0) * spacing
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Self.spacing) {
      ForEach(Array(list.items.enumerated()), id: \.offset) { _, item in
        row(item)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("Plan: " + list.items.map(\.text).joined(separator: ", "))
  }

  private func row(_ item: TaskList.Item) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 7) {
      Image(systemName: symbol(item.mark))
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle((item.mark == .now ? theme.ink : theme.ink3).color)
        .frame(width: 12)
      Text(item.text)
        .font(.system(size: 12.5, weight: item.mark == .now ? .semibold : .regular))
        .foregroundStyle(ink(item.mark).color)
        .strikethrough(item.mark == .skipped)
        .lineLimit(1)
        .truncationMode(.tail)
    }
    .frame(height: Self.rowHeight)
  }

  private func symbol(_ mark: TaskList.Mark) -> String {
    switch mark {
    case .todo: "circle"
    case .now: "circle.inset.filled"
    case .done: "checkmark"
    case .skipped: "minus"
    }
  }

  /// Ticked and skipped items are dimmed; the current one is full ink.
  private func ink(_ mark: TaskList.Mark) -> RGBA {
    switch mark {
    case .now: theme.ink
    case .todo: theme.ink2
    case .done, .skipped: theme.ink3
    }
  }
}
