/// A pane held under a finger and carried with it, shrinking about the point held as the finger
/// nears the top or the foot of the screen. Let go near either, or flicked toward one, it folds
/// away; anywhere else it settles back where it stood. Measured in the screen's points from its
/// top-left corner.
public struct PaneHold: Hashable, Sendable {
  /// The pane's size, as a share of its own, held at the top or the foot.
  public static let leastScale = 0.3
  /// How far toward the top or the foot the finger takes the pane to fold it away, as a share of
  /// the way there from where it came down.
  public static let foldingReach = 0.6
  /// How long a finger rests before letting go to have flicked nothing.
  public static let stillAfter = 0.15

  /// Where the finger came down on the pane.
  public let start: SIMD2<Double>
  /// How far it has carried the pane since.
  public var translation: SIMD2<Double>
  /// The screen's height.
  public let height: Double

  public init(start: SIMD2<Double>, translation: SIMD2<Double>, height: Double) {
    self.start = start
    self.translation = translation
    self.height = height
  }

  /// The pane's size, as a share of its own: whole where the finger came down, shrinking as it
  /// nears the top or the foot.
  public var scale: Double { 1 - (1 - Self.leastScale) * reach(translation.y) }

  /// Where the pane draws `point` of itself at rest: scaled about the point held, which keeps
  /// under the finger.
  public func carried(_ point: SIMD2<Double>) -> SIMD2<Double> { point * scale + shift }

  /// Where the screen's top-left corner is carried, once the pane is scaled about it.
  public var shift: SIMD2<Double> { start * (1 - scale) + translation }

  /// The finger's speed as it lets go, `resting` seconds after it last moved, from `measured`, the
  /// gesture's own, which keeps the speed the finger last moved at however long it then rests.
  public static func letGoVelocity(_ measured: SIMD2<Double>, resting: Double) -> SIMD2<Double> {
    measured * min(max(1 - resting / stillAfter, 0), 1)
  }

  /// Whether the pane, let go moving `velocity` points a second, folds away: let go near the top
  /// or the foot, or flicked toward one.
  public func folds(velocity: SIMD2<Double>) -> Bool {
    reach(translation.y + velocity.y * Flick.reach) >= Self.foldingReach
  }

  /// How fast the pane, let go moving `velocity` points a second, heads from where it is carried
  /// to `target`, as a share of the way there a second; nothing where it moves away or across.
  /// `centre` is the pane's centre at rest.
  public func approach(
    velocity: SIMD2<Double>, centre: SIMD2<Double>, target: SIMD2<Double>
  ) -> Double {
    let way = target - carried(centre)
    let length = (way * way).sum().squareRoot()
    guard length > 1 else { return 0 }
    return max((velocity * way).sum() / length, 0) / length
  }

  /// The share of the way from where the finger came down to the top or the foot, whichever
  /// `dy` heads for: 0 where it came down, 1 there and past it.
  private func reach(_ dy: Double) -> Double {
    let room = dy < 0 ? start.y : height - start.y
    return min(abs(dy) / max(room, 1), 1)
  }
}
