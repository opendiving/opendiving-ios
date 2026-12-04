/// The checked rows of the merge sheet, as the first and last index of a run of consecutive rows.
/// Always a span, never a free set: a dive left out of the middle would stay a dive of its own
/// inside the merged dive's time.
public struct DiveMergeSpan: Hashable, Sendable {
  public let first: Int
  public let last: Int

  public init(first: Int, last: Int) {
    self.first = first
    self.last = last
  }

  /// The rows checked on opening: the run of likely rows around row `current`, or that row alone
  /// where it is not one of them.
  public static func initial(_ rows: [DiveMergeCandidate], current: Int) -> DiveMergeSpan {
    var first = current
    var last = current
    guard rows.indices.contains(current), rows[current].likelySameDive else {
      return DiveMergeSpan(first: first, last: last)
    }
    while first > 0, rows[first - 1].likelySameDive { first -= 1 }
    while last < rows.count - 1, rows[last + 1].likelySameDive { last += 1 }
    return DiveMergeSpan(first: first, last: last)
  }

  /// The span after the diver toggles row `index`. Checking a row outside it takes every row
  /// between with it; unchecking one drops it and every row beyond it, away from row `current`,
  /// which never leaves.
  public func toggling(_ index: Int, current: Int) -> DiveMergeSpan {
    if index == current { return self }
    if index < first { return DiveMergeSpan(first: index, last: last) }
    if index > last { return DiveMergeSpan(first: first, last: index) }
    return index < current
      ? DiveMergeSpan(first: index + 1, last: last) : DiveMergeSpan(first: first, last: index - 1)
  }

  public func contains(_ index: Int) -> Bool {
    (first...last).contains(index)
  }

  public var count: Int { last - first + 1 }
}
