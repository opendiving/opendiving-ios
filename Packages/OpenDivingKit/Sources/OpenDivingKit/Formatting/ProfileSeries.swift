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

/// What one cell of the series grid reads at an instant.
public enum ProfileSeriesReading: Hashable, Sendable {
  /// A value per line of the channel the computer recorded, in the chart's order: one for each
  /// cylinder's tank pressure, one for any other channel.
  case values([Value])
  /// The computer's marker nearest the instant, nil where none is in reach.
  case marker(ProfileChartEvent?)

  public struct Value: Hashable, Sendable, Identifiable {
    /// The line's ``ProfileChartLine/id``.
    public var id: String
    /// `tank 2`, where the chart names cylinders.
    public var cylinder: String?
    /// `18.3 m`; nil with no instant, or where the line recorded nothing near enough.
    public var text: String?

    public init(id: String, cylinder: String?, text: String?) {
      self.id = id
      self.cylinder = cylinder
      self.text = text
    }
  }

  /// What VoiceOver reads for the cell: `tank 1 180 bar, tank 2 no reading`, or the marker's
  /// words.
  public var spoken: String {
    switch self {
    case .values(let values):
      values.map { value in
        [value.cylinder, value.text ?? "no reading"].compactMap(\.self).joined(separator: " ")
      }.joined(separator: ", ")
    case .marker(let event): event?.text ?? "no marker near"
    }
  }
}
