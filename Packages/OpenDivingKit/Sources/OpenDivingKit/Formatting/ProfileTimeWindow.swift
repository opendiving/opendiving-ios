import Foundation

/// The stretch of a profile's time axis on screen, in milliseconds. A chart that has not been
/// zoomed shows the whole dive; a pinch narrows the window and moves it with the fingers.
public struct ProfileTimeWindow: Hashable, Sendable {
  public private(set) var start: Int
  public private(set) var end: Int

  /// The shortest stretch of a dive the chart zooms in to.
  static let minimumSpan = 60_000

  /// How near the whole axis a span counts as the whole axis, as a fraction of it, so a
  /// pinch in and back out does not end a few rounding errors short and read as zoomed.
  private static let wholeAxisTolerance = 0.001

  /// The whole of an axis `duration` milliseconds long.
  public init(duration: Int) {
    start = 0
    end = duration
  }

  private init(start: Double, span: Double, duration: Int) {
    let span = min(duration, Int(span.rounded()))
    self.start = min(max(0, Int(start.rounded())), duration - span)
    end = self.start + span
  }

  public var span: Int { end - start }

  /// Whether the window shows less than the whole of an axis `duration` long.
  public func isZoomed(duration: Int) -> Bool {
    span < duration
  }

  /// Whether the window is wider than the narrowest the chart zooms in to on an axis `duration`
  /// long.
  public func canZoomIn(duration: Int) -> Bool {
    span > min(Self.minimumSpan, duration)
  }

  /// The instant `fraction` of the way across the window.
  public func instant(at fraction: Double) -> Double {
    Double(start) + fraction * Double(span)
  }

  /// How far across the window `instant` is: 0 at its start, 1 at its end, and past either
  /// outside it.
  public func fraction(of instant: Double) -> Double {
    (instant - Double(start)) / Double(max(span, 1))
  }

  /// This window magnified by `factor`, below 1 zooming out, about the instant `anchor`, which
  /// keeps its place across the plot; about the window's middle where there is no `anchor` or it
  /// is outside the window.
  public func zoomed(by factor: Double, about anchor: Double?, duration: Int) -> ProfileTimeWindow {
    let across = anchor.map(fraction(of:)).flatMap { (0...1).contains($0) ? $0 : nil } ?? 0.5
    return scaled(by: factor, from: across, to: across, duration: duration)
  }

  /// How long a zoom button's tap takes over its step.
  public static let stepDuration = 0.3

  /// This window `seconds` into a press of a zoom button, zoomed about `anchor` as
  /// ``zoomed(by:about:duration:)`` does: a tap by one doubling, eased out over
  /// ``stepDuration``, and a press `holding` by a doubling a second. Done once the step is, or
  /// the zoom can go no further that way.
  public func zoomStep(
    zoomIn: Bool, holding: Bool, after seconds: Double, about anchor: Double?, duration: Int
  ) -> (window: ProfileTimeWindow, isDone: Bool) {
    let progress = min(1, seconds / Self.stepDuration)
    let doublings = holding ? seconds : 1 - pow(1 - progress, 3)
    let next = zoomed(
      by: pow(2, zoomIn ? doublings : -doublings), about: anchor, duration: duration)
    let isAtLimit =
      zoomIn ? !next.canZoomIn(duration: duration) : !next.isZoomed(duration: duration)
    return (next, isAtLimit || (!holding && progress == 1))
  }

  /// This window magnified by `factor`, below 1 zooming out, keeping the instant `from` of
  /// the way across it at `to` of the way across the result: fingers that slide pass their
  /// two midpoints, so the dive stays under them, and a `factor` of 1 only moves the window.
  /// The span stays between ``minimumSpan`` and the whole axis, and the window on the axis.
  public func scaled(by factor: Double, from: Double, to: Double, duration: Int)
    -> ProfileTimeWindow
  {
    guard factor > 0, factor.isFinite else { return self }
    let anchor = instant(at: from)
    let fitted = max(Double(min(Self.minimumSpan, duration)), Double(span) / factor)
    let next =
      fitted >= Double(duration) * (1 - Self.wholeAxisTolerance) ? Double(duration) : fitted
    return ProfileTimeWindow(start: anchor - to * next, span: next, duration: duration)
  }
}
