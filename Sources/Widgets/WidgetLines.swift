import Foundation

/// Reads a widget the model writes, a line at a time (plan 57; docs/research/widgets.md §5). It can be read again with
/// more of its words at any time, so the widget grows as the model writes.
public enum WidgetLines {
  /// More than this is cut: a widget is a glance, not a page.
  static let lineLimit = 40
  /// Characters past this are dropped, unread.
  public static let textLimit = 8_000
  static let wordLimit = 160
  static let rowLimit = 12
  static let columnLimit = 6
  static let tickLimit = 20
  static let pointLimit = 12

  /// `isWhole`: no more words are coming, so the last line counts even without its line break.
  public static func read(_ text: String, isWhole: Bool) -> WidgetCard? {
    var lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    if !isWhole { _ = lines.popLast() }
    var widget = WidgetCard("")
    for line in lines.prefix(lineLimit).map({ $0.trimmingCharacters(in: .whitespaces) }) {
      let before = widget
      add(line, to: &widget)
      // One that can't be drawn is shown as words, so a slip never loses the answer. A first row draws with the next.
      if widget == before, let words = words(line) { widget.blocks.append(.words(words)) }
    }
    guard !widget.title.isEmpty || !widget.blocks.isEmpty else { return nil }
    widget.blocks = widget.blocks.map(withoutEmptyColumn)
    widget.summary = summary(widget)
    return widget
  }

  private static func add(_ line: String, to widget: inout WidgetCard) {
    guard let mark = line.first else { return }
    switch mark {
    case "#":
      let title = clean(String(line.drop { $0 == "#" }))
      if widget.title.isEmpty { widget.title = title } else if !title.isEmpty { widget.blocks.append(.words(title)) }
    case "!":
      let cells = cells(line)
      guard let figure = cells.first, !figure.isEmpty else { return }
      let words = cells.count > 1 ? cells[1] : ""
      widget.blocks.append(
        .figure(figure, words: words, symbol: cells.count > 2 ? WidgetCard.Symbol(word: cells[2]) : nil))
    case "=":
      let cells = cells(line)
      guard cells.count > 1 else { return }
      let fact = WidgetCard.Fact(cells[0], cells[1])
      // Three fit in a row.
      if case .facts(let facts) = widget.blocks.last, facts.count < 3 {
        widget.blocks[widget.blocks.count - 1] = .facts(facts + [fact])
      } else {
        widget.blocks.append(.facts([fact]))
      }
    case "~": addChart(cells(line), to: &widget)
    case "|":
      let row = Array(cells(line).prefix(columnLimit))
      // The rule markdown puts under a header.
      if row.allSatisfy({ !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } }) { return }
      if case .table(let header, let rows) = widget.blocks.last {
        guard rows.count < rowLimit else { return }
        let even = Array((row + Array(repeating: "", count: header.count)).prefix(header.count))
        widget.blocks[widget.blocks.count - 1] = .table(header: header, rows: rows + [even])
      } else {
        widget.blocks.append(.table(header: row, rows: []))
      }
    case "-", "•", "*":
      if var tick = tick(line) {
        guard !tick.words.isEmpty else { return }
        tick.id = widget.blocks.reduce(0) { if case .ticks(let ticks) = $1 { $0 + ticks.count } else { $0 } }
        if case .ticks(let ticks) = widget.blocks.last {
          if ticks.count < tickLimit { widget.blocks[widget.blocks.count - 1] = .ticks(ticks + [tick]) }
        } else {
          widget.blocks.append(.ticks([tick]))
        }
        widget.stay = .untilClosed
        return
      }
      let cells = cells(line)
      guard let first = cells.first, !first.isEmpty else { return }
      if cells.count > 1 {
        let time = WidgetCard.Fact(first, cells.dropFirst().joined(separator: " "))
        if case .times(let times) = widget.blocks.last {
          if times.count < rowLimit { widget.blocks[widget.blocks.count - 1] = .times(times + [time]) }
        } else {
          widget.blocks.append(.times([time]))
        }
      } else if case .items(let items) = widget.blocks.last {
        if items.count < rowLimit { widget.blocks[widget.blocks.count - 1] = .items(items + [first]) }
      } else {
        widget.blocks.append(.items([first]))
      }
    default: widget.blocks.append(.words(clean(line)))
    }
  }

  /// `- [ ] Passport`, or `- [x] Charger`.
  private static func tick(_ line: String) -> WidgetCard.Tick? {
    let rest = line.dropFirst().trimmingCharacters(in: .whitespaces)
    guard let mark = ["[ ]", "[x]", "[X]", "[]"].first(where: rest.hasPrefix) else { return nil }
    return WidgetCard.Tick(
      words: clean(String(rest.dropFirst(mark.count))), isDone: mark.lowercased() == "[x]")
  }

  /// Some models start every row with an empty cell.
  private static func withoutEmptyColumn(_ block: WidgetCard.Block) -> WidgetCard.Block {
    guard case .table(let header, let rows) = block, header.count > 1, !rows.isEmpty,
      ([header] + rows).allSatisfy({ $0.first?.isEmpty == true })
    else { return block }
    return .table(header: Array(header.dropFirst()), rows: rows.map { Array($0.dropFirst()) })
  }

  /// The line without its marks. Nil for one with nothing to read: a blank, a table's rule, a row past the limit.
  private static func words(_ line: String) -> String? {
    guard let mark = line.first, mark != "|", mark != "#" else { return nil }
    var parts = cells(line)
    if mark == "~", ["bars", "bar", "line"].contains(parts.first?.lowercased()) { parts.removeFirst() }
    let words = parts.filter { !$0.isEmpty }.joined(separator: ", ")
    return words.contains { $0.isLetter || $0.isNumber } ? words : nil
  }

  /// `line | 9am 7 | 12pm 10`: each point's last word is its number, or its last two: "828 m".
  private static func addChart(_ cells: [String], to widget: inout WidgetCard) {
    let points = cells.dropFirst().prefix(pointLimit).compactMap { cell -> WidgetCard.Point? in
      let words = cell.split(separator: " ")
      let isUnit = words.count > 2 && words.last?.contains(where: \.isNumber) == false
      let shown = words.suffix(isUnit ? 2 : 1).joined(separator: " ")
      guard words.count > 1, let value = number(shown[...]) else { return nil }
      let isBare = shown.allSatisfy { $0.isNumber || ".,-".contains($0) }
      return WidgetCard.Point(words.dropLast(isUnit ? 2 : 1).joined(separator: " "), value, words: isBare ? nil : shown)
    }
    // All or nothing: a chart that leaves some out would mislead.
    guard points.count > 1, points.count == min(cells.count - 1, pointLimit) else { return }
    switch cells.first?.lowercased() {
    case "line": widget.blocks.append(.line(points, unit: ""))
    // Bars start at nothing, so a value below it can't be one.
    // A model that names the chart instead of its kind means bars.
    default: if points.allSatisfy({ $0.value >= 0 }) { widget.blocks.append(.bars(points)) }
    }
  }

  static func number(_ word: Substring) -> Double? {
    let digits = word.filter { $0.isASCII && ($0.isNumber || $0 == "." || $0 == "-") }
    guard let value = Double(digits), value.isFinite, abs(value) < 1e15 else { return nil }
    // "$1.2M" and "900K" side by side. A small "m" is metres.
    let after = word.drop { !$0.isNumber }.drop { $0.isNumber || ".,".contains($0) }
      .prefix { $0.isLetter || $0 == " " }.trimmingCharacters(in: .whitespaces)
    switch after {
    case "k", "K": return value * 1e3
    case "M", "million": return value * 1e6
    case "B", "bn", "billion": return value * 1e9
    default: return value
    }
  }

  private static func cells(_ line: String) -> [String] {
    var body = line.dropFirst()
    if body.last == "|" { body = body.dropLast() }
    return body.split(separator: "|", omittingEmptySubsequences: false).map { clean(String($0)) }
  }

  private static func clean(_ text: String) -> String {
    String(text.replacing("**", with: "").trimmingCharacters(in: .whitespaces).prefix(wordLimit))
  }

  /// The model wrote it, so it only needs reminding of what it is.
  private static func summary(_ widget: WidgetCard) -> String {
    "a widget you wrote, titled “\(plain(widget.title.isEmpty ? "untitled" : widget.title))”"
  }
}
