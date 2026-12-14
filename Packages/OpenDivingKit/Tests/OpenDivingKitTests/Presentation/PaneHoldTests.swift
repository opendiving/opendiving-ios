import OpenDivingKit
import Testing

struct PaneHoldTests {
  /// Held `y` points down a screen 800 tall, moved `dy` down and `dx` across.
  private func hold(_ dy: Double, across dx: Double = 0, from y: Double = 400) -> PaneHold {
    PaneHold(start: SIMD2(200, y), translation: SIMD2(dx, dy), height: 800)
  }

  private func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

  @Test func thePaneIsWholeWhereTheFingerCameDown() {
    #expect(hold(0).scale == 1)
  }

  @Test func thePaneShrinksAsTheFingerNearsTheTopOrTheFoot() {
    // Half way to the top, and half way to the foot from higher up.
    #expect(near(hold(-200).scale, 0.65))
    #expect(near(hold(250, from: 300).scale, 0.65))
    #expect(hold(-100).scale > hold(-200).scale)
  }

  @Test func thePaneIsLeastAtTheEdgeAndPastIt() {
    #expect(near(hold(-400).scale, PaneHold.leastScale))
    #expect(near(hold(-600).scale, PaneHold.leastScale))
    #expect(near(hold(400).scale, PaneHold.leastScale))
  }

  @Test func aMoveAcrossLeavesThePaneWhole() {
    #expect(hold(0, across: 150).scale == 1)
  }

  @Test func thePointHeldStaysUnderTheFinger() {
    let held = hold(-250, across: -30)
    let point = held.carried(held.start)
    #expect(near(point.x, held.start.x + held.translation.x))
    #expect(near(point.y, held.start.y + held.translation.y))
  }

  @Test func thePaneFoldsLetGoNearTheTopOrTheFoot() {
    #expect(hold(-250).folds(velocity: .zero))
    #expect(hold(250).folds(velocity: .zero))
    #expect(!hold(-200).folds(velocity: .zero))
    #expect(!hold(200).folds(velocity: .zero))
  }

  @Test func aFlickTowardAnEdgeFoldsThePane() {
    #expect(hold(-100).folds(velocity: SIMD2(0, -800)))
    #expect(hold(100).folds(velocity: SIMD2(0, 800)))
  }

  @Test func aFlickBackKeepsThePane() {
    #expect(!hold(-300).folds(velocity: SIMD2(0, 800)))
  }

  @Test func aFingerThatRestsBeforeLettingGoFlicksNothing() {
    let measured = SIMD2(0.0, -800)
    #expect(PaneHold.letGoVelocity(measured, resting: 0) == measured)
    #expect(PaneHold.letGoVelocity(measured, resting: PaneHold.stillAfter / 2) == measured / 2)
    #expect(PaneHold.letGoVelocity(measured, resting: 0.9) == .zero)
    #expect(!hold(-117).folds(velocity: PaneHold.letGoVelocity(measured, resting: 0.9)))
  }

  @Test func theApproachIsTheShareOfTheWayASecondTowardTheTarget() {
    // The centre carried 100 points down, 300 from a target straight above.
    let held = hold(100)
    let centre = SIMD2(200.0, 400)
    let target = SIMD2(200.0, held.carried(centre).y - 300)
    #expect(near(held.approach(velocity: SIMD2(0, -600), centre: centre, target: target), 2))
    #expect(near(held.approach(velocity: SIMD2(500, -600), centre: centre, target: target), 2))
  }

  @Test func aPaneMovingAwayFromTheTargetHasNoApproach() {
    let held = hold(100)
    let target = SIMD2(200.0, 0)
    #expect(held.approach(velocity: SIMD2(0, 600), centre: SIMD2(200, 400), target: target) == 0)
  }
}
