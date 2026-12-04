/// `GET /dive/{uuid}/merge-candidates`: the run of dives holding one dive, earliest first and that
/// dive's own row among them, and whether the app suggests merging the likely pieces of it.
public struct DiveMergeCandidates: Codable, Hashable, Sendable {
  /// Empty for a dive with no dive-computer recording.
  public let dives: [DiveMergeCandidate]
  /// True while at least two rows are likely one dive, until the diver keeps them separate.
  public let mergeSuggested: Bool
}
