/// A measured number as a form's box shows it and takes it, in the units it is typed in.
extension Measure {
  /// What the box shows for a stored metric value; empty for none.
  public func entryText(_ metric: Double?, _ units: UnitSystem) -> String {
    metric.map { UnitFormat.number($0, self, UnitPreferences(all: units)) } ?? ""
  }

  /// What the box's text stores: nil for an empty box, the metric value of a number, rounded as
  /// the web commits it, and a sentence for text that is not one. A whole-metre dimension drops
  /// what was typed after the point, whichever units it was typed in.
  public func entered(_ text: String, _ units: UnitSystem) -> Result<Double?, EntryText> {
    guard !text.trimmedOfWhitespace.isEmpty else { return .success(nil) }
    guard var typed = DecimalEntry.parse(text) else {
      return .failure(EntryText(message: DecimalEntry.message(text) ?? "Enter a number."))
    }
    if metricDecimals == 0 { typed.round(.towardZero) }
    return .success(fromDisplay(typed, units))
  }
}
