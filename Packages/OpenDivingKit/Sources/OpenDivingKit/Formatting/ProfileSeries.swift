import Foundation

/// One cell of the profile's series grid: a channel, or the markers, as one computer recorded
/// it. What the chart plots is a set of these.
public struct ProfileSeries: Hashable, Sendable {
  public enum Kind: Hashable, Sendable {
    case channel(ProfileChannel)
    case markers

    /// `Depth (m)`, `Markers`: a row of the grid.
    public func label(_ units: UnitPreferences) -> String {
      switch self {
      case .channel(let channel): channel.label + " (" + channel.display(units).unit + ")"
      case .markers: "Markers"
      }
    }
  }

  public var computer: ProfileComputer.ID
  public var kind: Kind

  public init(computer: ProfileComputer.ID, kind: Kind) {
    self.computer = computer
    self.kind = kind
  }
}
