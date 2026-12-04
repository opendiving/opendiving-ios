import Foundation

/// What a merge produced: the earliest dive, read back whole, and the dives no read finds again.
public struct DiveMergeResult: Codable, Hashable, Sendable {
  public let dive: DiveReadWithMixtures
  /// In the order they were absorbed.
  public let removedDiveUuids: [UUID]
}
