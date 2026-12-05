/// Which of an axis's labels to draw so that none overlaps another, on a plot too short for
/// all of them.
public enum AxisLabelFit {
  /// For each of `extents` — a label's span down the axis, in points — whether to draw it. Each
  /// in turn is drawn unless it comes within `gap` of one drawn before it, so the earlier win,
  /// and evenly spaced labels given top to bottom thin to every second, third, … from the top.
  public static func drawn(_ extents: [ClosedRange<Double>], gap: Double) -> [Bool] {
    var kept: [ClosedRange<Double>] = []
    return extents.map { extent in
      let isClear = kept.allSatisfy {
        extent.lowerBound >= $0.upperBound + gap || extent.upperBound + gap <= $0.lowerBound
      }
      if isClear { kept.append(extent) }
      return isClear
    }
  }
}
