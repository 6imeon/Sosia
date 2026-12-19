import Overlay

/// The checklist the model keeps for a task of several steps (docs/plan/17-steer-and-checklist.md). It writes the
/// list with the `plan` tool, ticks items as it goes and changes them when the user changes course. Pure: the host
/// keeps one, and the overlay shows it. Holds what the user asked for: never log it.
nonisolated struct TaskPlan: Equatable, Sendable {
  enum State: String, Sendable {
    case todo
    case done
    case skipped
  }

  struct Item: Equatable, Sendable {
    var text: String
    var state: State
  }

  /// One change, by item number as the list stood before the call (from 1), so changes in one call don't shift
  /// each other's numbers.
  enum Change: Equatable, Sendable {
    /// A new item, after item `after`, or at the end.
    case add(String, after: Int?)
    case rewrite(Int, String)
    case done(Int)
    case skip(Int)
    case remove(Int)

    /// The kinds of change, as the `plan` tool names them.
    enum Kind: String, CaseIterable, Sendable {
      case done, skip, rewrite, remove, add
    }

    /// A change from the tool's parts: every kind but `add` needs `item`; `add` and `rewrite` need `text`.
    init(_ kind: Kind, item: Int?, text: String?) throws(Bad) {
      func number() throws(Bad) -> Int {
        guard let item else { throw Bad(words: "bad_args: \(kind.rawValue) needs item") }
        return item
      }
      func words() throws(Bad) -> String {
        guard let text else { throw Bad(words: "bad_args: \(kind.rawValue) needs text") }
        return text
      }
      switch kind {
      case .done: self = .done(try number())
      case .skip: self = .skip(try number())
      case .remove: self = .remove(try number())
      case .rewrite: self = .rewrite(try number(), try words())
      case .add: self = .add(try words(), after: item)
      }
    }
  }

  struct Bad: Error, Equatable {
    let words: String
  }

  static let itemLimit = 12
  static let textLimit = 80

  private(set) var items: [Item]

  /// A new list, every item to do. All or nothing.
  init(set texts: [String]) throws(Bad) {
    guard !texts.isEmpty else { throw Bad(words: "bad_args: set needs at least one item") }
    var items: [Item] = []
    for text in texts { items.append(Item(text: try Self.clean(text), state: .todo)) }
    try Self.checkCount(items.count)
    self.items = items
  }

  /// Applies every change, or none if one is wrong.
  mutating func apply(_ changes: [Change]) throws(Bad) {
    guard !changes.isEmpty else { throw Bad(words: "bad_args: changes is empty") }
    // Each slot remembers its number before the call; new items have none, and remember what they went after.
    var slots: [(number: Int?, after: Int?, item: Item, removed: Bool)] = items.enumerated().map {
      ($0.offset + 1, nil, $0.element, false)
    }
    // An item removed in this call can't change, but a new item can still go after it, in its place.
    func slot(_ number: Int, removedToo: Bool = false) throws(Bad) -> Int {
      guard let index = slots.firstIndex(where: { $0.number == number }) else {
        throw Bad(words: "bad_args: there is no item \(number); the list has \(items.count)")
      }
      guard removedToo || !slots[index].removed else {
        throw Bad(words: "bad_args: item \(number) was removed in this call")
      }
      return index
    }
    for change in changes {
      switch change {
      case .add(let text, let after):
        let item = Item(text: try Self.clean(text), state: .todo)
        guard let after else {
          slots.append((nil, nil, item, false))
          continue
        }
        var index = try slot(after, removedToo: true) + 1
        // After the item and any added after it already in this call, so they keep their order.
        while index < slots.count, slots[index].number == nil, slots[index].after == after { index += 1 }
        slots.insert((nil, after, item, false), at: index)
      case .rewrite(let number, let text):
        slots[try slot(number)].item.text = try Self.clean(text)
      case .done(let number):
        slots[try slot(number)].item.state = .done
      case .skip(let number):
        slots[try slot(number)].item.state = .skipped
      case .remove(let number):
        slots[try slot(number)].removed = true
      }
    }
    let kept = slots.filter { !$0.removed }.map(\.item)
    try Self.checkCount(kept.count)
    items = kept
  }

  /// The first item still to do: the one being worked on.
  var currentIndex: Int? { items.firstIndex { $0.state == .todo } }
  var current: Item? { currentIndex.map { items[$0] } }

  /// Every item is done or skipped (an empty list is finished too).
  var isFinished: Bool { currentIndex == nil }

  /// "2/5": where the item being worked on stands among those not skipped. Nil once finished.
  var progress: String? {
    guard let current = currentIndex else { return nil }
    let before = items[..<current].filter { $0.state != .skipped }.count
    return "\(before + 1)/\(items.filter { $0.state != .skipped }.count)"
  }

  /// The whole list for a tool result.
  func render() -> String {
    let head = progress.map { "plan, on \($0):" } ?? "plan: every item is done or skipped, so it is cleared"
    let current = currentIndex
    let lines = items.enumerated().map { index, item in
      let mark =
        switch item.state {
        case .done: "[done]"
        case .skipped: "[skipped]"
        case .todo: index == current ? "[now]" : "[ ]"
        }
      return "\(index + 1). \(mark) \(item.text)"
    }
    return ([head] + lines).joined(separator: "\n")
  }

  /// The line that ends each acting tool's result. Nil once finished.
  var progressLine: String? {
    guard let progress, let current else { return nil }
    return "plan \(progress), now: \"\(current.text)\""
  }

  /// A checklist left from an earlier turn, for the next turn's note: the model takes it up or clears it.
  var carriedNote: String {
    "A plan from an earlier turn is still open, and hidden:\n\(render())\nIf this request carries on with it, "
      + "change it with plan; if it is about something else, clear it with plan."
  }

  /// What the overlay shows.
  var overlayList: TaskList {
    let current = currentIndex
    return TaskList(
      items: items.enumerated().map { index, item in
        let mark: TaskList.Mark =
          switch item.state {
          case .done: .done
          case .skipped: .skipped
          case .todo: index == current ? .now : .todo
          }
        return TaskList.Item(text: item.text, mark: mark)
      },
      progress: progress)
  }

  /// One line, trimmed, at most `textLimit` characters.
  static func clean(_ text: String) throws(Bad) -> String {
    let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    guard !words.isEmpty else { throw Bad(words: "bad_args: an item is empty") }
    guard words.count <= textLimit else {
      throw Bad(words: "bad_args: an item is longer than \(textLimit) characters; say it shorter")
    }
    return words
  }

  private static func checkCount(_ count: Int) throws(Bad) {
    guard count <= itemLimit else {
      throw Bad(words: "bad_args: a plan holds at most \(itemLimit) items; group the steps")
    }
  }
}
