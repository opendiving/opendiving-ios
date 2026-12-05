import Foundation

/// One row of the merge sheet's list, as the view draws it.
public struct DiveMergeRow: Hashable, Sendable, Identifiable {
  public let id: UUID
  /// `#212`.
  public let number: String
  /// `10:41`, or `Nov 21, 2026, 09:30` on another day than the list's first row.
  public let start: String
  /// `6min · 5 m`.
  public let figures: String
  /// `Shearwater Perdix 2 · WALKP001 (P)`, where the rows come from more than one computer.
  public let device: String?
  /// `Clock 1h ahead of this dive's`, where the server placed the row by its depth line.
  public let clock: String?
  /// The dive the sheet was opened from, whose row never leaves the span.
  public let isCurrent: Bool
  public let isChecked: Bool
  /// `4min at the surface` above it; nil for the first row and where the dives overlap.
  public let surfaceBefore: String?
  /// The server stops, or starts, thinking the dives one here: the gap above is set apart.
  public let isBoundary: Bool
  /// Number, start with its day, time in the water and depth.
  public let accessibilityLabel: String

  /// The day the list's first row starts on, on the clock of the dive asked about, which heads
  /// the list: `Nov 20, 2026`.
  public static func day(_ rows: [DiveMergeCandidate], today: CalendarDate? = .today()) -> String? {
    rows.first.map {
      let days = Int((DiveMergeAxis.onAskedClock($0) / 86_400).rounded(.down))
      return DateText.diveDate(.day(CalendarDate(daysSinceEpoch: days)), relativeTo: today)
    }
  }

  /// Every row of `rows`, checked where `span` holds it.
  public static func rows(
    _ rows: [DiveMergeCandidate], current: Int, span: DiveMergeSpan, units: UnitPreferences,
    today: CalendarDate? = .today()
  ) -> [DiveMergeRow] {
    let firstDay = day(rows, today: today)
    let labelsDevices = Set(rows.map(DiveMergeAxis.device)).count > 1
    return rows.enumerated().map { index, row in
      let day = DateText.diveDate(row.startTime, relativeTo: today)
      let time = DateText.diveTime(row.startTime)
      var figures = [DateText.minutes(seconds: row.submergedTime)]
      // 0 m is a reading.
      if let depth = row.maxDepth { figures.append(UnitFormat.depth(depth, units, decimals: 0)) }
      let measured = figures.joined(separator: " · ")
      let surface = row.surfaceTimeBefore ?? 0
      let clock = DateText.clockApart(seconds: row.clockAhead ?? 0).map {
        "Clock \($0) of this dive's"
      }
      return DiveMergeRow(
        id: row.uuid,
        number: "#\(row.diveNumber)",
        start: day == firstDay ? time : "\(day), \(time)",
        figures: measured,
        device: labelsDevices ? DiveMergeAxis.device(row) : nil,
        clock: clock,
        isCurrent: index == current,
        isChecked: span.contains(index),
        surfaceBefore: index > 0 && surface > 0 ? DiveMergeText.surfaceTime(seconds: surface) : nil,
        isBoundary: index > 0 && rows[index - 1].likelySameDive != row.likelySameDive,
        accessibilityLabel:
          "#\(row.diveNumber), \(DateText.diveDateTime(row.startTime, relativeTo: today)), "
          + measured + (clock.map { ", " + $0 } ?? ""))
    }
  }
}
