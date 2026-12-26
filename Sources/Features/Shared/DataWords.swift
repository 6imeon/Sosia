/// Somebody else's words, put before the model as data.
nonisolated enum DataWords {
  /// With nothing in it that could end the quotation it stands in.
  static func plain(_ text: String, _ limit: Int) -> String {
    let safe = text.unicodeScalars.filter {
      $0.properties.generalCategory != .control && $0.properties.generalCategory != .format
        && !"“”\"<>".unicodeScalars.contains($0)
    }
    return String(String(String.UnicodeScalarView(safe)).prefix(limit))
  }
}
