import Foundation

/// A flight to price (plan 60). It is all the web session is told.
public struct FareAsk: Sendable, Equatable {
  public let from: String
  public let to: String
  /// 2027-02-10, or a month as 2027-02.
  public let out: String
  /// The day back. Nil for one way, or when only a month is known.
  public let back: String?
  /// A day with no day back is one way. A month is only when it is said: `back="none"`.
  let isOneWay: Bool

  private let leaves: Date
  private let returns: Date?
  var isMonth: Bool { out.count == 7 }

  init(from: String, to: String, out: String, back: String?, now: Date = .now) throws(WidgetTrouble) {
    guard !Place.isHere(from), !Place.isHere(to) else { throw WidgetTrouble("Which city would you fly from?") }
    guard from.lowercased() != to.lowercased() else { throw WidgetTrouble("That starts and ends in one place.") }
    guard let leaves = Self.day(out) else { throw WidgetTrouble("When would you fly?") }
    let isMonth = out.count == 7
    let first = Self.stamp(now)
    guard out >= first.prefix(out.count) else { throw WidgetTrouble("That day has gone. When would you fly?") }
    let isSaidOneWay = back?.lowercased() == "none"
    let back = isMonth || isSaidOneWay ? nil : back
    let returns = back.flatMap { $0.count == 10 ? Self.day($0) : nil }
    guard back == nil || returns.map({ $0 >= leaves }) == true else {
      throw WidgetTrouble("When would you fly back?")
    }
    (self.from, self.to, self.out, self.leaves, self.returns) = (from, to, out, leaves, returns)
    (self.back, isOneWay) = (back, isSaidOneWay || !isMonth && back == nil)
  }

  private static let calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
  }()

  /// Only a real day or month, written in full.
  private static func day(_ words: String) -> Date? {
    let parts = words.split(separator: "-", omittingEmptySubsequences: false)
    let numbers = parts.compactMap { part in part.allSatisfy(\.isASCII) ? Int(part) : nil }
    guard [7, 10].contains(words.count), numbers.count == parts.count, [2, 3].contains(numbers.count),
      let date = calendar.date(
        from: DateComponents(year: numbers[0], month: numbers[1], day: numbers.count == 3 ? numbers[2] : 1)),
      stamp(date, .gmt).hasPrefix(words)
    else { return nil }
    return date
  }

  private static func stamp(_ date: Date, _ zone: TimeZone = .current) -> String {
    date.formatted(Date.ISO8601FormatStyle(timeZone: zone).year().month().day())
  }

  private static func said(_ date: Date, _ style: Date.FormatStyle) -> String {
    var style = style
    (style.locale, style.timeZone, style.calendar) = (Locale(identifier: "en_GB"), .gmt, calendar)
    return date.formatted(style)
  }

  /// "10 to 17 February", "28 February to 3 March", "6 March, one way", "February 2027" or "February 2027, one way".
  var dates: String {
    let day = Date.FormatStyle().day().month(.wide)
    if isMonth { return month + (isOneWay ? ", one way" : "") }
    guard let returns else { return Self.said(leaves, day) + ", one way" }
    let isOneMonth = Self.calendar.isDate(leaves, equalTo: returns, toGranularity: .month)
    return Self.said(leaves, isOneMonth ? Date.FormatStyle().day() : day) + " to " + Self.said(returns, day)
  }

  private var month: String { Self.said(leaves, Date.FormatStyle().month(.wide).year()) }

  var title: String { "\(from) to \(to), \(dates)" }

  /// What the session is asked, with nothing of the conversation in it.
  public func words(now: Date = .now) -> String {
    let when =
      isMonth
      ? (isOneWay ? "one way, " : "") + "in \(month), on any days"
      : back.map { "return, out \(out), back \($0)" } ?? "one way, on \(out)"
    return "Today is \(Self.stamp(now)). Flights from \(from) to \(to), \(when)."
  }

  /// Google reads the trip from words. It is opened only by the owner's click.
  var page: URL? {
    let when = isMonth ? "in \(month)" : "on \(out)" + (back.map { " through \($0)" } ?? "")
    let words = (isOneWay ? "One way flights" : "Flights") + " from \(from) to \(to) \(when)"
    return try? WebFetch.url("https://www.google.com/travel/flights", [("q", words)])
  }
}

/// The prices a web search found (plan 60). They are signs of what a flight costs, not offers.
enum Fares {
  /// The lines the session wrote. They came from web pages, so only a line with a price in its place is taken, each part
  /// short and plain.
  static func read(_ text: String) -> [WidgetCard.Fare] {
    let fares = text.split(whereSeparator: \.isNewline).compactMap { line -> WidgetCard.Fare? in
      let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
      guard parts.count == 4, let price = price(parts[0]) else { return nil }
      let fare = WidgetCard.Fare(
        price: price, airline: plain(parts[1], limit: 40), detail: plain(parts[2], limit: 90).capitalisedFirst,
        site: plain(parts[3], limit: 30))
      return [fare.airline, fare.detail, fare.site].contains("") ? nil : fare
    }
    return Array(fares.prefix(most))
  }

  private static let most = 4
  static let source = "Found on the web just now. Check before you book"

  /// "£412", "€68.05", "1,240 SEK" or "from $176". Words before it on its line are left out, as a model can say what it is
  /// doing first: "Let me search. £412". Nil when there is no price.
  static func price(_ words: String) -> String? {
    let line = words.replacing(#/\s+/#, with: " ").replacing(#/.*[:!?…]|.*\.(?!\d)(?=.*\d)/#, with: "")
    var price = plain(line, limit: 200).trimmingCharacters(in: CharacterSet(charactersIn: " *-•–."))
    let isFrom = price.lowercased().hasPrefix("from ")
    if isFrom { price = String(price.dropFirst(5)) }
    guard
      let parts = price.wholeMatch(
        of: #/(\p{L}{0,3} ?\p{Sc}|\p{L}{1,3})? ?\d{1,3}([ ,.’']?\d{2,3})*([.,]\d{1,2})? ?(\p{Sc}|\p{L}{1,3})?/#),
      [parts.1, parts.4].contains(where: { $0.map(isCurrency) == true })
    else { return nil }
    return (isFrom ? "from " : "") + price
  }

  private static func isCurrency(_ words: Substring) -> Bool {
    words.contains(#/\p{Sc}/#) || codes.contains(String(words))
  }

  private static let codes = Set(Locale.commonISOCurrencyCodes).union([
    "kr", "Kr", "zł", "Kč", "Ft", "Fr", "Rs", "R", "RM", "Rp", "lei", "лв",
  ])

  enum State { case looking, found([WidgetCard.Fare]), none(String) }

  static func card(_ ask: FareAsk, _ state: State) -> WidgetCard {
    var card = WidgetCard(
      ask.title, buttons: ask.page.map { [.init("Google Flights", .open($0), isMain: true)] } ?? [])
    switch state {
    case .looking:
      card.blocks = [.words("Looking for fares…")]
      card.spoken = "I’m looking for fares to \(ask.to). They’ll come up on the card."
      card.summary = "flight prices, still being looked for"
    case .found(let fares):
      card.blocks = [.fares(fares)]
      card.source = source
      // Not "the lowest": they can be for other dates, and in other currencies.
      card.spoken = fares.first.map { "I found \($0.price) with \($0.airline). The dates are on the card." }
      card.summary =
        "flight prices found on the web, signs and not offers: "
        + fares.map { "\($0.price) \($0.airline), \($0.detail), from \($0.site)" }.joined(separator: "; ")
    case .none(let words):
      card.blocks = [.words(words)]
      card.spoken = words
      card.summary = words
    }
    return card
  }
}
