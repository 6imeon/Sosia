import Foundation

/// Rates from Frankfurter (plan 57): once a working day, from central banks. Only the two currencies are sent.
struct Rate: Decodable, Equatable {
  let rates: [String: Double]

  static func url(from: String, to: String) throws -> URL {
    try WebFetch.url("https://api.frankfurter.dev/v1/latest", [("base", from), ("symbols", to)])
  }

  static func widget(amount: Double, from: String, to: String, rate: Double) -> WidgetCard {
    let exchange = WidgetCard.Exchange(amount: amount, from: from, to: to, rate: rate)
    let (gives, gets) = (WidgetCard.Exchange.words(amount, from), WidgetCard.Exchange.words(amount * rate, to))
    let each = rate.formatted(.number.precision(.significantDigits(5)).locale(Locale(identifier: "en_GB")))
    return WidgetCard(
      "\(name(from).capitalisedFirst) to \(name(to))", blocks: [.exchange(exchange)],
      source: "1 \(from) is \(each) \(to). Daily rate by Frankfurter", spoken: "That’s \(gets).",
      summary: "\(gives) is \(gets), at \(each) \(to) for 1 \(from). The user can slide it to another amount")
  }

  /// "Pounds" rather than "British pounds", for the few most asked about.
  private static func name(_ code: String) -> String {
    let short = ["GBP": "pounds", "EUR": "euros", "USD": "US dollars", "JPY": "yen", "CHF": "Swiss francs"]
    return short[code] ?? Locale(identifier: "en_GB").localizedString(forCurrencyCode: code) ?? code
  }
}
