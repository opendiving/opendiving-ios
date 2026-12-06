/// A pane slid open or closed by a finger across it, its edge `span` points from closed to open
/// and keeping under the finger, which settles open or closed where the finger lets go, a flick
/// carrying on as a scroll would.
public enum PaneSlide {
  /// How open the pane is with its edge `translation` points toward open from where the slide
  /// began: 0 closed, 1 open, and no further either way.
  public static func openness(wasOpen: Bool, dragged translation: Double, span: Double) -> Double {
    min(1, max(0, (wasOpen ? 1 : 0) + translation / max(span, 1)))
  }

  /// Whether the pane settles open, let go `dragged` points toward open while moving that way at
  /// `velocity` points a second.
  public static func settlesOpen(wasOpen: Bool, dragged: Double, velocity: Double, span: Double)
    -> Bool
  {
    openness(wasOpen: wasOpen, dragged: dragged + velocity * Flick.reach, span: span) > 0.5
  }
}
