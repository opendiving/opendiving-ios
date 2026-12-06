/// One finger on the full screen's plot, its place in points across the plot from the leading
/// edge: a tap puts the crosshair down, a drag that lands on the crosshair carries it without its
/// jumping to the finger, and any other drag pans a zoomed plot or, on a whole one, reads it.
public struct ProfilePlotTouch: Hashable, Sendable {
  /// What the finger does to the plot as it moves.
  public enum Move: Hashable, Sendable {
    /// The crosshair goes to this instant.
    case crosshair(Double)
    /// The plot shows this window.
    case pan(ProfileTimeWindow)
  }

  private enum Kind: Hashable, Sendable {
    /// Carrying the crosshair `offset` milliseconds from the finger, from where it stood.
    case crosshair(offset: Double, before: Double?)
    /// On a zoomed plot, not yet moved: a tap so far.
    case still
    /// Moving the window it landed on, the instant `from` of the way across under the finger.
    case pan(from: Double)
    /// Joined by a second finger, which has the plot until both lift.
    case spent
  }

  /// How far a finger moves before it is a drag rather than a tap.
  static let tapSlop = 10.0
  /// How near the crosshair a finger lands to take it: half a 44-point target.
  static let crosshairReach = 22.0

  /// The window the finger landed on.
  private let start: ProfileTimeWindow
  private let width: Double
  private let duration: Int
  private var kind: Kind

  /// A finger landing `x` points across a plot `width` wide showing `window` of an axis
  /// `duration` long, the crosshair at `held`.
  public init(x: Double, width: Double, window: ProfileTimeWindow, duration: Int, held: Double?) {
    start = window
    self.width = max(width, 1)
    self.duration = duration
    if let held, (0...1).contains(window.fraction(of: held)),
      abs(window.fraction(of: held) * self.width - x) <= Self.crosshairReach
    {
      kind = .crosshair(
        offset: held - Self.instant(at: x, width: self.width, in: window), before: held)
    } else if window.isZoomed(duration: duration) {
      kind = .still
    } else {
      kind = .crosshair(offset: 0, before: held)
    }
  }

  /// The finger at `x`, `distance` points from where it landed, with `window` on the plot.
  public mutating func moved(to x: Double, distance: Double, window: ProfileTimeWindow) -> Move? {
    switch kind {
    case .crosshair(let offset, _):
      let instant = Self.instant(at: x, width: width, in: window) + offset
      return .crosshair(min(Double(window.end), max(Double(window.start), instant)))
    case .still:
      guard distance > Self.tapSlop else { return nil }
      kind = .pan(from: x / width)
      return .pan(start)
    case .pan(let from):
      return .pan(start.scaled(by: 1, from: from, to: x / width, duration: duration))
    case .spent:
      return nil
    }
  }

  /// Where the crosshair goes as the finger lifts at `x` with `window` on the plot: down there
  /// after a tap on a zoomed plot, and nil, where a drag left it, otherwise.
  public func lifted(at x: Double, window: ProfileTimeWindow) -> Double? {
    kind == .still ? Self.instant(at: x, width: width, in: window) : nil
  }

  /// A second finger joining, which takes the plot from this one until both lift: the crosshair
  /// goes back to where it stood before this finger carried it, and stays at `held` otherwise.
  public mutating func joined(held: Double?) -> Double? {
    defer { kind = .spent }
    if case .crosshair(_, let before) = kind { return before }
    return held
  }

  /// The instant `x` points across, held to the window.
  private static func instant(at x: Double, width: Double, in window: ProfileTimeWindow) -> Double {
    window.instant(at: min(1, max(0, x / width)))
  }
}
