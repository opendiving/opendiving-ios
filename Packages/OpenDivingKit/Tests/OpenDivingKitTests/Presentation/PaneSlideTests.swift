import OpenDivingKit
import Testing

struct PaneSlideTests {
  @Test func thePaneOpensAsFarAsTheFingerHasSlid() {
    #expect(PaneSlide.openness(wasOpen: false, dragged: 60, span: 240) == 0.25)
    #expect(PaneSlide.openness(wasOpen: true, dragged: -60, span: 240) == 0.75)
  }

  @Test func thePaneGoesNoFurtherThanOpenOrClosed() {
    #expect(PaneSlide.openness(wasOpen: false, dragged: 500, span: 240) == 1)
    #expect(PaneSlide.openness(wasOpen: false, dragged: -500, span: 240) == 0)
    #expect(PaneSlide.openness(wasOpen: true, dragged: 500, span: 240) == 1)
  }

  @Test func aSlowSlideSettlesOnTheSideOfHalfWayItEndedOn() {
    #expect(PaneSlide.settlesOpen(wasOpen: false, dragged: 130, velocity: 0, span: 240))
    #expect(!PaneSlide.settlesOpen(wasOpen: false, dragged: 100, velocity: 0, span: 240))
    #expect(!PaneSlide.settlesOpen(wasOpen: true, dragged: -130, velocity: 0, span: 240))
  }

  @Test func aFlickCarriesThePanePastHalfWay() {
    #expect(PaneSlide.settlesOpen(wasOpen: false, dragged: 40, velocity: 500, span: 240))
    #expect(!PaneSlide.settlesOpen(wasOpen: true, dragged: -40, velocity: -500, span: 240))
  }

  @Test func aFlickBackKeepsThePaneWhereItWas() {
    #expect(!PaneSlide.settlesOpen(wasOpen: false, dragged: 150, velocity: -500, span: 240))
  }
}
