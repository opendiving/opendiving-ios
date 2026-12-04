import Foundation

/// The checked dives at their real places on one axis, a lane per computer, and what they add up
/// to. Scaled to the checked rows alone, so the first block starts at the left edge and the last
/// ends at the right.
public struct DiveMergePreview: Hashable, Sendable {
  /// One dive on its lane, every measure a fraction of the lane.
  public struct Block: Hashable, Sendable, Identifiable {
    public let id: UUID
    public let start: Double
    public let width: Double
    /// Its depth against the deepest checked, never under a sliver that still shows.
    public let height: Double
    /// Its depth curve, each point a fraction of its own deepest; empty draws none.
    public let outline: [Double]
  }

  public struct Lane: Hashable, Sendable, Identifiable {
    public let device: String
    public let blocks: [Block]

    public var id: String { device }
  }

  /// `6 dives become dive #210`, or what is missing while fewer than two are checked.
  public let headline: String
  public let lanes: [Lane]
  /// Each lane is labelled only where there are several.
  public var labelsLanes: Bool { lanes.count > 1 }
  public let startClock: String
  public let endClock: String
  /// `38min in the water · 12min at the surface · 9 m`; nil where there is nothing to say.
  public let facts: String?
  public let accessibilityLabel: String

  /// The shortest block drawn, as a fraction of the lane, so a shallow dive still shows.
  static let minimumHeight = 0.08

  /// The preview of `rows[span]`, its clocks read off every row's shared axis.
  public static func of(
    _ rows: [DiveMergeCandidate], span: DiveMergeSpan, units: UnitPreferences
  ) -> DiveMergePreview {
    let checked = Array(rows[span.first...span.last])
    let (start, end) = DiveMergeAxis.bounds(checked) ?? (0, 0)
    let length = Double(max(end - start, 1))
    let lanes = DiveMergeAxis.lanes(checked)
    let depths = checked.compactMap(\.maxDepth)
    let deepest = depths.max()

    var facts = lanes.map { lane in
      DateText.minutes(seconds: lane.rows.reduce(0) { $0 + $1.submergedTime }) + " in the water"
        + (lanes.count > 1 ? " on \(lane.device)" : "")
    }
    let surface = checked.dropFirst().reduce(0) { $0 + ($1.surfaceTimeBefore ?? 0) }
    if surface > 0 { facts.append(DateText.minutes(seconds: surface) + " at the surface") }
    if let deepest { facts.append(UnitFormat.depth(deepest, units, decimals: 0)) }

    let startClock = DiveMergeAxis.clock(rows, at: start)
    let endClock = DiveMergeAxis.clock(rows, at: end)
    return DiveMergePreview(
      headline: checked.count < 2
        ? DiveMergeText.pickAnother
        : DiveMergeText.headline(count: checked.count, survivor: checked[0].diveNumber),
      lanes: lanes.map { lane in
        Lane(
          device: lane.device,
          blocks: lane.rows.map { row in
            let outline = row.depthOutline?.values ?? []
            let depth = row.maxDepth ?? Double(max(0, outline.max() ?? 0)) / 100
            let height = deepest.flatMap { $0 > 0 ? depth / $0 : nil } ?? 1
            return Block(
              id: row.uuid,
              start: Double(row.startOnAxis - start) / length,
              width: Double(row.endOnAxis - row.startOnAxis) / length,
              height: max(height, minimumHeight),
              outline: DiveCardContent.normalizedOutline(outline))
          })
      },
      startClock: startClock,
      endClock: endClock,
      facts: facts.isEmpty ? nil : facts.joined(separator: " · "),
      accessibilityLabel: "The checked dives on one time axis, \(startClock) to \(endClock)")
  }
}
