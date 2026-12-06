import Testing

@testable import OpenDivingKit

/// A plot 1,000 points wide over a dive 1,000 seconds long, so the whole dive is a second a
/// point.
struct ProfilePlotTouchTests {
  private let duration = 1_000_000
  private let width = 1000.0
  private var whole: ProfileTimeWindow { ProfileTimeWindow(duration: duration) }

  /// 100 s to 300 s: a fifth of a second a point.
  private var zoomed: ProfileTimeWindow {
    whole.scaled(by: 5, from: 0.125, to: 0.125, duration: duration)
  }

  private func touch(at x: Double, on window: ProfileTimeWindow, held: Double?)
    -> ProfilePlotTouch
  {
    ProfilePlotTouch(x: x, width: width, window: window, duration: duration, held: held)
  }

  @Test func theZoomedWindowIsTheOneTheseTestsMean() {
    #expect(zoomed.start == 100_000)
    #expect(zoomed.end == 300_000)
  }

  @Test func aFingerOnAWholePlotReadsItWhereverItLands() {
    var finger = touch(at: 300, on: whole, held: nil)
    #expect(finger.moved(to: 400, distance: 100, window: whole) == .crosshair(400_000))
    #expect(finger.lifted(at: 400, window: whole) == nil)
  }

  @Test func aFingerLandingOnTheCrosshairCarriesItWithoutAJump() {
    var finger = touch(at: 510, on: whole, held: 500_000)
    #expect(finger.moved(to: 610, distance: 100, window: whole) == .crosshair(600_000))
  }

  @Test func aCarriedCrosshairStaysOnTheWindow() {
    var finger = touch(at: 500, on: zoomed, held: 200_000)
    #expect(finger.moved(to: 2000, distance: 1500, window: zoomed) == .crosshair(300_000))
  }

  @Test func aTapOnAZoomedPlotPutsTheCrosshairDown() {
    var finger = touch(at: 746, on: zoomed, held: nil)
    #expect(finger.moved(to: 750, distance: 4, window: zoomed) == nil)
    #expect(finger.lifted(at: 750, window: zoomed) == 250_000)
  }

  @Test func aDragOffTheCrosshairPansAZoomedPlot() {
    var finger = touch(at: 500, on: zoomed, held: 100_000)
    // The drag starts where the finger has got to, so the plot does not jump to it.
    #expect(finger.moved(to: 600, distance: 100, window: zoomed) == .pan(zoomed))
    let panned = finger.moved(to: 700, distance: 200, window: zoomed)
    #expect(panned == .pan(zoomed.scaled(by: 1, from: 0.6, to: 0.7, duration: duration)))
    #expect(finger.lifted(at: 700, window: zoomed) == nil)
  }

  @Test func aCrosshairOffThePlotIsNotTakenFromItsEdge() {
    var finger = touch(at: 0, on: zoomed, held: 50_000)
    #expect(finger.moved(to: 5, distance: 5, window: zoomed) == nil)
  }

  @Test func aSecondFingerPutsTheCarriedCrosshairBack() {
    var finger = touch(at: 500, on: whole, held: 500_000)
    _ = finger.moved(to: 700, distance: 200, window: whole)
    #expect(finger.joined(held: 700_000) == 500_000)
    #expect(finger.moved(to: 800, distance: 300, window: whole) == nil)
    #expect(finger.lifted(at: 800, window: whole) == nil)
  }

  @Test func aSecondFingerTakesAReadingFingersCrosshairAway() {
    var finger = touch(at: 300, on: whole, held: nil)
    _ = finger.moved(to: 400, distance: 100, window: whole)
    #expect(finger.joined(held: 400_000) == nil)
  }

  @Test func aSecondFingerLeavesACrosshairThisOneDidNotCarry() {
    var finger = touch(at: 500, on: zoomed, held: 120_000)
    #expect(finger.joined(held: 120_000) == 120_000)
    #expect(finger.lifted(at: 500, window: zoomed) == nil)
  }
}
