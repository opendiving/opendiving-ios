/// The time axis a merge's rows share, which the server measures and the phone only reads.
public enum DiveMergeAxis {
  /// Where `rows` start and end on their axis, in milliseconds; nil for no rows.
  public static func bounds(_ rows: [DiveMergeCandidate]) -> (start: Int, end: Int)? {
    guard let start = rows.map(\.startOnAxis).min(), let end = rows.map(\.endOnAxis).max()
    else { return nil }
    return (start, end)
  }

  /// The wall-clock time at `milliseconds` on the axis, `10:41`, on the clock of the dive asked
  /// about. The axis counts from the earliest span among `rows`, whose start less its
  /// `clockAhead` pins it to that clock.
  public static func clock(_ rows: [DiveMergeCandidate], at milliseconds: Int) -> String {
    guard let anchor = rows.min(by: { $0.startOnAxis < $1.startOnAxis }) else { return "" }
    let seconds = onAskedClock(anchor) + Double(milliseconds - anchor.startOnAxis) / 1000
    let minutes = Int((seconds / 60).rounded(.down))
    let ofDay = ((minutes % 1440) + 1440) % 1440
    return CalendarDate.pad(ofDay / 60, 2) + ":" + CalendarDate.pad(ofDay % 60, 2)
  }

  /// `row`'s start on the clock of the dive asked about, in seconds since 1970 on that clock; a
  /// start that carries only its day counts from its midnight.
  static func onAskedClock(_ row: DiveMergeCandidate) -> Double {
    let start =
      row.startTime.wallClock?.secondsSinceEpoch
      ?? Double(row.startTime.calendarDate.daysSinceEpoch) * 86_400
    return start - Double(row.clockAhead ?? 0)
  }

  /// A row's computer as a recording's row names it, or ``DiveMergeText/unnamedDevice``.
  public static func device(_ row: DiveMergeCandidate) -> String {
    row.device.flatMap {
      RecordingLabels.device(brand: $0.brand, model: $0.model, serial: $0.serial, name: $0.name)
    } ?? DiveMergeText.unnamedDevice
  }

  /// `rows` by computer, a lane each, in the order each computer first appears.
  public static func lanes(_ rows: [DiveMergeCandidate]) -> [(
    device: String, rows: [DiveMergeCandidate]
  )] {
    var lanes: [(device: String, rows: [DiveMergeCandidate])] = []
    for row in rows {
      let device = device(row)
      if let index = lanes.firstIndex(where: { $0.device == device }) {
        lanes[index].rows.append(row)
      } else {
        lanes.append((device, [row]))
      }
    }
    return lanes
  }
}
