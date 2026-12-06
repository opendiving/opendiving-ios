import Foundation

/// A dive computer as the profile chart names it: a column of the series grid and of the
/// readout.
public struct ProfileComputer: Hashable, Sendable, Identifiable {
  /// The recording's uuid.
  public var id: UUID
  /// `Perdix 3`.
  public var name: String
  /// `P3`.
  public var initials: String
  /// Its place among the dive's charted recordings, the primary 0, which picks the pattern its
  /// lines are drawn in.
  public var position: Int

  public init(id: UUID, name: String, initials: String, position: Int) {
    self.id = id
    self.name = name
    self.initials = initials
    self.position = position
  }
}

/// One computer's samples, and where they start on the time axis the dive's recordings share.
public struct ProfileRecording: Hashable, Sendable {
  public var computer: ProfileComputer
  /// Milliseconds from the earliest recording's start.
  public var start: Int
  public var profile: RecordingProfileRead

  public init(computer: ProfileComputer, start: Int, profile: RecordingProfileRead) {
    self.computer = computer
    self.start = start
    self.profile = profile
  }
}
