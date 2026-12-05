import Foundation

/// One computer's record of a dive. Ordinal 0 is the primary, whose profile is "the" profile.
public struct RecordingRead: Codable, Hashable, Sendable {
  public let uuid: UUID
  public let ordinal: Int
  public let device: RecordingDevice?
  /// The mode the device ran in, as the API sent it; null means not recorded.
  public let mode: String?
  public let decoModel: RecordingDecoModel?
  /// The water density the device was set to, as the API sent it.
  public let salinity: String?
  /// This device's own start; the profile's times count from it.
  public let startedAt: DiveTimestamp?
  /// Where this recording's own 0 lies on the time axis the dive's recordings share, in
  /// milliseconds from the earliest one's start. Nil where the server could not place it: no
  /// samples, no start, or a start too far from the first recording's.
  public let startOnDiveAxis: Int?
  /// Seconds this computer's clock read ahead of the dive's time, negative behind, as the server
  /// works it out from the depth lines; 0 where it leaves the clock as read. ``startedAt`` is the
  /// clock as read. Nil from a server that predates it, which reads as 0.
  public let clockAhead: Int?
  public let files: [DiveFileInfo]
  public let profile: DiveProfileInfo?
  /// When the recording was made on the server; a merged dive keeps the older one, so a file's
  /// own `createdAt` is its upload.
  public let createdAt: DiveTimestamp
  public let updatedAt: DiveTimestamp?
  /// Percent.
  public let cnsStart: Double?
  public let cnsEnd: Double?
  public let otuStart: Double?
  public let otuEnd: Double?
  /// Bar.
  public let surfacePressureBar: Double?
}
