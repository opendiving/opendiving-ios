import Foundation
import OpenDivingKit
import Testing

/// What the merge sheet and the suggestion say over the recorded runs: a training session of
/// seven dives on one computer, the first six likely one dive, and a session worn on two.
struct DiveMergeContentTests {
  private func session() throws -> [DiveMergeCandidate] {
    try KitFixture.decode(DiveMergeCandidates.self, "dive-merge-candidates").dives
  }

  private let today = CalendarDate(year: 2026, month: 12, day: 4)

  @Test func theLikelyRunAroundTheDiveIsCheckedOnOpening() throws {
    let rows = try session()
    #expect(DiveMergeSpan.initial(rows, current: 2) == DiveMergeSpan(first: 0, last: 5))
    // The seventh is listed, not likely: opened from it, it is checked alone.
    #expect(DiveMergeSpan.initial(rows, current: 6) == DiveMergeSpan(first: 6, last: 6))
  }

  @Test func theSpanGrowsAndShrinksAwayFromTheDive() {
    let span = DiveMergeSpan(first: 0, last: 5)
    // Unchecking a row after the dive drops it and every row after it.
    #expect(span.toggling(3, current: 2) == DiveMergeSpan(first: 0, last: 2))
    // Unchecking one before drops it and every row before it.
    #expect(span.toggling(1, current: 2) == DiveMergeSpan(first: 2, last: 5))
    // Checking one outside takes every row between.
    #expect(
      DiveMergeSpan(first: 2, last: 2).toggling(6, current: 2) == DiveMergeSpan(first: 2, last: 6))
    #expect(span.toggling(6, current: 2) == DiveMergeSpan(first: 0, last: 6))
    // The dive's own row never leaves.
    #expect(span.toggling(2, current: 2) == span)
  }

  @Test func eachRowSaysWhenWhatAndTheSurfaceBeforeIt() throws {
    let candidates = try session()
    let rows = DiveMergeRow.rows(
      candidates, current: 2, span: DiveMergeSpan(first: 0, last: 5), units: .metric,
      today: today)
    #expect(rows.map(\.number) == ["#1", "#2", "#3", "#4", "#5", "#6", "#7"])
    #expect(rows.map(\.start) == ["10:41", "10:49", "10:54", "11:06", "11:13", "11:26", "12:06"])
    #expect(rows[0].figures == "6min · 5 m")
    #expect(rows[0].device == nil)
    #expect(rows.map(\.isChecked) == [true, true, true, true, true, true, false])
    #expect(rows.map(\.isCurrent) == [false, false, true, false, false, false, false])
    #expect(rows[0].surfaceBefore == nil)
    #expect(rows[1].surfaceBefore == "2min at the surface")
    #expect(rows[6].surfaceBefore == "35min at the surface")
    #expect(rows.map(\.isBoundary) == [false, false, false, false, false, false, true])
    #expect(rows[2].accessibilityLabel == "#3, Nov 20, 2026, 10:54, 9min · 8 m")
    #expect(DiveMergeRow.day(candidates, today: today) == "Nov 20, 2026")
  }

  @Test func rowsFromTwoComputersNameTheirsAndTheDayStaysTheListsHead() throws {
    let rows = try KitFixture.decode(
      DiveMergeCandidates.self, "dive-merge-candidates-two-computers"
    ).dives
    let shown = DiveMergeRow.rows(
      rows, current: 3, span: DiveMergeSpan.initial(rows, current: 3), units: .metric,
      today: today)
    #expect(shown[0].figures == "7min · 8 m")
    #expect(shown[0].device == "Shearwater Perdix 2 · WALKP001 (P)")
    #expect(shown[1].device == "Suunto Ocean · WALKO001 (O)")
    // Overlapping dives state no surface time.
    #expect(shown[1].surfaceBefore == nil)
    #expect(shown[4].surfaceBefore == "6min at the surface")
    #expect(shown.allSatisfy { $0.isChecked })
  }

  @Test func thePreviewIsScaledToTheCheckedDives() throws {
    let rows = try session()
    let preview = DiveMergePreview.of(rows, span: DiveMergeSpan(first: 0, last: 5), units: .metric)
    #expect(preview.headline == "6 dives become dive #1")
    #expect(preview.lanes.count == 1)
    #expect(!preview.labelsLanes)
    let blocks = try #require(preview.lanes.first?.blocks)
    #expect(blocks.count == 6)
    #expect(blocks.first?.start == 0)
    let last = try #require(blocks.last)
    #expect(abs(last.start + last.width - 1) < 1e-9)
    // The 11:13 dive is 11 of the 50 minutes from 10:41 to 11:31.
    #expect(abs(blocks[4].width - 0.22) < 1e-9)
    // One depth scale for every block: the deepest curve reaches the lane's foot, a 5 m dive's
    // five ninths of the way down.
    #expect(blocks[4].outline.max() == 1)
    #expect(abs((blocks[0].outline.max() ?? 0) - 5.0 / 9) < 1e-9)
    #expect(preview.startClock == "10:41")
    #expect(preview.endClock == "11:31")
    #expect(preview.facts == "38min in the water · 12min at the surface · 9 m")
    #expect(preview.accessibilityLabel == "The checked dives on one time axis, 10:41 to 11:31")
  }

  @Test func onePickedDiveAsksForAnother() throws {
    let candidates = try session()
    let preview = DiveMergePreview.of(
      candidates, span: DiveMergeSpan(first: 2, last: 2), units: .metric)
    #expect(preview.headline == "Pick at least one more dive to merge.")
    #expect(preview.facts == "9min in the water · 8 m")
  }

  @Test func twoComputersDrawALaneEachAndSayEachOnesTime() throws {
    let rows = try KitFixture.decode(
      DiveMergeCandidates.self, "dive-merge-candidates-two-computers"
    ).dives
    let preview = DiveMergePreview.of(
      rows, span: DiveMergeSpan.initial(rows, current: 3), units: .metric)
    #expect(
      preview.lanes.map(\.device) == [
        "Shearwater Perdix 2 · WALKP001 (P)", "Suunto Ocean · WALKO001 (O)",
      ])
    #expect(preview.labelsLanes)
    #expect(preview.startClock == "09:30")
    #expect(preview.endClock == "10:09")
    #expect(
      preview.facts
        == "28min in the water on Shearwater Perdix 2 · WALKP001 (P) · 33min in the water on "
        + "Suunto Ocean · WALKO001 (O) · 6min at the surface · 10 m")
  }

  @Test func theSuggestionCountsTheLikelyDives() throws {
    let candidates = try KitFixture.decode(DiveMergeCandidates.self, "dive-merge-candidates")
    let suggestion = DiveMergeSuggestion.of(candidates)
    #expect(suggestion?.heading == "This dive and 5 others look like one dive")
    #expect(suggestion?.span == "6 dives between 10:41 and 11:31.")
    let kept = try KitFixture.decode(
      DiveMergeCandidates.self, "dive-merge-candidates-kept-separate")
    #expect(DiveMergeSuggestion.of(kept) == nil)
    #expect(
      DiveMergeText.suggestionHeading(likely: 2) == "This dive and 1 other look like one dive")
  }

  @Test func theSentencesCountTheDives() {
    #expect(DiveMergeText.surfaceTime(seconds: 59) == "Less than a minute at the surface")
    #expect(DiveMergeText.surfaceTime(seconds: 90) == "2min at the surface")
    #expect(DiveMergeText.merged(count: 6, survivor: 1) == "6 dives merged. They are now dive #1.")
    #expect(
      DiveMergeText.consequences(survivor: 1, count: 2).contains(
        "The other dive is deleted for good."))
    #expect(
      DiveMergeText.consequences(survivor: 1, count: 6).contains(
        "The other 5 dives are deleted for good."))
  }

  /// The two-computer session with its first row a dive the server placed by its depth line, its
  /// computer's clock a day and an hour ahead of the dive asked about's.
  private func placedByItsLine() throws -> [DiveMergeCandidate] {
    var object =
      try JSONSerialization.jsonObject(
        with: KitFixture.data("dive-merge-candidates-two-computers")) as? [String: Any] ?? [:]
    var dives = object["dives"] as? [[String: Any]] ?? []
    dives[0]["start_time"] = "2026-11-22T10:30:00+02:00"
    dives[0]["clock_ahead"] = 90_000
    object["dives"] = dives
    return try APICoding.decoder().decode(
      DiveMergeCandidates.self, from: JSONSerialization.data(withJSONObject: object)
    ).dives
  }

  @Test func aRowPlacedByItsLineSaysHowFarItsClockIsAndKeepsItsOwnStart() throws {
    let rows = try placedByItsLine()
    let shown = DiveMergeRow.rows(
      rows, current: 3, span: DiveMergeSpan.initial(rows, current: 3), units: .metric,
      today: today)
    #expect(DiveMergeRow.day(rows, today: today) == "Nov 21, 2026")
    #expect(shown[0].start == "Nov 22, 2026, 10:30")
    #expect(shown[0].clock == "Clock 1 day 1h ahead of this dive's")
    #expect(shown[0].accessibilityLabel.hasSuffix(", Clock 1 day 1h ahead of this dive's"))
    #expect(shown[1].start == "09:30")
    #expect(shown[1...].allSatisfy { $0.clock == nil })
  }

  @Test func theAxisClockIsTheAskedDivesWhenARowPlacedByItsLineStartsIt() throws {
    let rows = try placedByItsLine()
    let preview = DiveMergePreview.of(
      rows, span: DiveMergeSpan.initial(rows, current: 3), units: .metric)
    #expect(preview.startClock == "09:30")
    #expect(preview.endClock == "10:09")
    #expect(DiveMergeAxis.clock(rows, at: 0) == "09:30")
  }

  @Test func aRowFromAServerThatPredatesTheClockKeepsItsClockAsRead() throws {
    var object =
      try JSONSerialization.jsonObject(
        with: KitFixture.data("dive-merge-candidates-two-computers")) as? [String: Any] ?? [:]
    object["dives"] = (object["dives"] as? [[String: Any]] ?? []).map {
      var row = $0
      row["clock_ahead"] = nil
      return row
    }
    let rows = try APICoding.decoder().decode(
      DiveMergeCandidates.self, from: JSONSerialization.data(withJSONObject: object)
    ).dives
    #expect(rows.allSatisfy { $0.clockAhead == nil })
    #expect(DiveMergeAxis.clock(rows, at: 0) == "09:30")
    #expect(
      DiveMergeRow.rows(
        rows, current: 3, span: DiveMergeSpan.initial(rows, current: 3), units: .metric,
        today: today
      ).allSatisfy { $0.clock == nil })
  }
}
