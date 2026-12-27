import WidgetFacts

/// Where a card goes, and comes from.
struct CardScreen {
  var start: () -> Int
  /// False when the card has gone.
  var show: (Int, WidgetCard) -> Bool
  var close: (Int) -> Void
}
