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

  @Test func aRowsTopWinsOverThePlotAndThePlotOverARowsBottom() {
    let fit = AxisLabelFit.leading(
      rows: [(top: 0...13, bottom: 40...53)], plot: [10...23, 30...43, 60...73], gap: 2)
    #expect(fit.rows.map(\.top) == [true])
    #expect(fit.rows.map(\.bottom) == [false])
    #expect(fit.plot == [false, true, true])
  }

  @Test func eachRowKeepsItsOwnTopAndBottom() {
    let fit = AxisLabelFit.leading(
      rows: [(top: 0...13, bottom: 20...33), (top: 50...63, bottom: 70...83)], plot: [],
      gap: 2)
    #expect(fit.rows.map(\.top) == [true, true])
    #expect(fit.rows.map(\.bottom) == [true, true])
    #expect(fit.plot.isEmpty)
  }
}
