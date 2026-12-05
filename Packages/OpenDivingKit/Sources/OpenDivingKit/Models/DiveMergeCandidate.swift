import Foundation

/// One dive of the run a merge is offered over: what a neighbour carries, where the dive lies in
/// time, and whether the server thinks it the same dive as the one asked about.
public struct DiveMergeCandidate: Codable, Hashable, Sendable, Identifiable {
  public let uuid: UUID
  public let diveNumber: Int
  public let startTime: DiveTimestamp
  public let maxDepth: Double?
  public let submergedTime: Int
  /// The dive asked about's own row among them, and never a freedive beside another.
  public let likelySameDive: Bool
  /// Seconds at the surface after the rows above it, 0 where they overlap; nil on the first row.
  public let surfaceTimeBefore: Int?
  /// Where its recordings start on one axis the rows share, in milliseconds from the earliest.
  public let startOnAxis: Int
  public let endOnAxis: Int
  /// Seconds this dive's clock read ahead of the dive asked about's, negative behind; not 0 only
  /// on a row the server placed by its depth line. ``startTime`` is the dive's own clock and
  /// ``startOnAxis`` already takes this away. Nil from a server that predates it, which reads as 0.
  public let clockAhead: Int?
  /// The device of the recording ``depthOutline`` is drawn from, or of the primary recording.
  public let device: RecordingDevice?
  public let depthOutline: DepthOutline?

  public var id: UUID { uuid }
}
