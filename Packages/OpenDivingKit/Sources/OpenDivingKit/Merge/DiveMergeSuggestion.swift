/// The card below a dive's hero where it is likely one of several pieces a computer logged apart.
public struct DiveMergeSuggestion: Hashable, Sendable {
  /// `This dive and 5 others look like one dive`.
  public let heading: String
  /// `6 dives between 10:41 and 11:31.`
  public let span: String

  public init(heading: String, span: String) {
    self.heading = heading
    self.span = span
  }

  /// The suggestion `candidates` make, or nil where the server makes none.
  public static func of(_ candidates: DiveMergeCandidates) -> DiveMergeSuggestion? {
    guard candidates.mergeSuggested else { return nil }
    let likely = candidates.dives.filter(\.likelySameDive)
    guard let bounds = DiveMergeAxis.bounds(likely) else { return nil }
    return DiveMergeSuggestion(
      heading: DiveMergeText.suggestionHeading(likely: likely.count),
      span: DiveMergeText.suggestionSpan(
        count: likely.count, from: DiveMergeAxis.clock(candidates.dives, at: bounds.start),
        to: DiveMergeAxis.clock(candidates.dives, at: bounds.end)))
  }
}
