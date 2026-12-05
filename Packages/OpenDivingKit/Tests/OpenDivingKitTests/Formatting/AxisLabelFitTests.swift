import OpenDivingKit
import Testing

struct AxisLabelFitTests {
  /// Labels `height` tall centred every `spacing` points from the top.
  private func labels(_ count: Int, every spacing: Double, height: Double) -> [ClosedRange<Double>]
  {
    (0..<count).map { index in
      let middle = Double(index) * spacing
      return (middle - height / 2)...(middle + height / 2)
    }
  }

  @Test func labelsWithRoomAreAllDrawn() {
    let drawn = AxisLabelFit.drawn(labels(6, every: 30, height: 13), gap: 2)
    #expect(drawn == [true, true, true, true, true, true])
  }

  @Test func crowdedLabelsThinToEveryOtherFromTheTop() {
    let drawn = AxisLabelFit.drawn(labels(6, every: 12, height: 13), gap: 2)
    #expect(drawn == [true, false, true, false, true, false])
  }

  @Test func twoLineLabelsThinFurther() {
    let drawn = AxisLabelFit.drawn(labels(6, every: 12, height: 26), gap: 2)
    #expect(drawn == [true, false, false, true, false, false])
  }

  @Test func anEarlierLabelWinsOverOneItOverlaps() {
    let drawn = AxisLabelFit.drawn([20...33, 10...23, 28...41], gap: 2)
    #expect(drawn == [true, false, false])
  }

  @Test func aLabelLeftOutHoldsNoRoom() {
    let drawn = AxisLabelFit.drawn([0...13, 10...23, 20...33], gap: 2)
    #expect(drawn == [true, false, true])
  }

  @Test func labelsMeetingExactlyTheGapAreBothDrawn() {
    #expect(AxisLabelFit.drawn([0...13, 15...28], gap: 2) == [true, true])
  }
}
