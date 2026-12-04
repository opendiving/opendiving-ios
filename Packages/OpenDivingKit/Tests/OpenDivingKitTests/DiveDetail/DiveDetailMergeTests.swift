import Foundation
import OpenDivingKit
import Synchronization
import Testing

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// A dive page's merge: the server's run of dives around it, the suggestion, *Keep them
/// separate*, and the page after a merge.
@MainActor
struct DiveDetailMergeTests {
  private let diveID = UUID(uuidString: "01a20000-0000-7000-8000-000000000001")!
  private var wire: String { diveID.uuidString.lowercased() }

  /// The recorded session with this page's dive as its third row.
  private func candidates(_ name: String = "dive-merge-candidates") throws -> String {
    try KitFixture.text(name).replacingOccurrences(
      of: "01a24055-bfae-77e6-8079-1a783f94eddd", with: wire)
  }

  private func session(_ routes: [String: StubTransport.Response]) throws -> (
    Session, StubTransport
  ) {
    var all = routes
    if all["GET dive/\(wire)"] == nil {
      all["GET dive/\(wire)"] = .json(try KitFixture.text("dive-two-recordings"))
    }
    let transport = StubTransport(routes: all)
    return (Session.stub(transport: transport), transport)
  }

  @Test func aDiveInASessionOffersTheMergeAndSuggestsIt() async throws {
    let (session, _) = try session([
      "GET dive/\(wire)/merge-candidates": .json(try candidates())
    ])
    let model = DiveDetailModel(session: session, diveUUID: diveID)
    await model.load()

    #expect(model.offersMerge)
    #expect(model.mergeSuggestion?.heading == "This dive and 5 others look like one dive")
    let sheet = try #require(model.mergeModel())
    #expect(sheet.current == 2)
    #expect(sheet.span == DiveMergeSpan(first: 0, last: 5))
  }

  @Test func aHandEnteredDiveAsksForNoCandidates() async throws {
    let handEntered = UUID(uuidString: "01a30000-0000-7000-8000-000000000001")!
    let transport = StubTransport(routes: [
      "GET dive/\(handEntered.uuidString.lowercased())": .json(try KitFixture.text("dive-edit"))
    ])
    let model = DiveDetailModel(session: Session.stub(transport: transport), diveUUID: handEntered)
    await model.load()

    #expect(model.content != nil)
    #expect(!model.offersMerge)
    #expect(
      !transport.requests.map(StubTransport.routeKey).contains { $0.hasSuffix("merge-candidates") })
  }

  @Test func aDiveAloneIsOfferedNothing() async throws {
    let alone = #"{"dives":[],"merge_suggested":false}"#
    let (session, _) = try session(["GET dive/\(wire)/merge-candidates": .json(alone)])
    let model = DiveDetailModel(session: session, diveUUID: diveID)
    await model.load()

    #expect(!model.offersMerge)
    #expect(model.mergeModel() == nil)
    #expect(model.mergeSuggestion == nil)
  }

  @Test func keepingThemSeparateTakesTheSuggestionAway() async throws {
    let kept = try candidates().replacingOccurrences(
      of: #""merge_suggested": true"#, with: #""merge_suggested": false"#)
    let (session, transport) = try session([
      "GET dive/\(wire)/merge-candidates": .json(try candidates()),
      "POST dive/\(wire)/keep-separate": .json(kept),
    ])
    let model = DiveDetailModel(session: session, diveUUID: diveID)
    await model.load()
    #expect(model.mergeSuggestion != nil)

    await model.keepSeparate()
    #expect(
      transport.requests.last.map(StubTransport.routeKey) == "POST dive/\(wire)/keep-separate")
    #expect(model.mergeSuggestion == nil)
    // The dives can still be merged.
    #expect(model.offersMerge)
    #expect(model.notice == DiveMergeText.keptSeparate)
    #expect(!model.isKeepingSeparate)
  }

  @Test func keepingThemSeparateThatFailsLeavesTheSuggestion() async throws {
    let (session, _) = try session([
      "GET dive/\(wire)/merge-candidates": .json(try candidates()),
      "POST dive/\(wire)/keep-separate": .json("", status: 500),
    ])
    let model = DiveDetailModel(session: session, diveUUID: diveID)
    await model.load()

    await model.keepSeparate()
    #expect(model.mergeSuggestion != nil)
    #expect(model.keepSeparateError == DiveMergeText.keepFailed)
    #expect(model.notice == nil)
  }

  @Test func aMergeAnotherDiveSurvivedStepsToIt() async throws {
    let result = try KitFixture.decode(DiveMergeResult.self, "dive-merge-result")
    let survivor = result.dive.uuid.uuidString.lowercased()
    let (session, _) = try session([
      "GET dive/\(wire)/merge-candidates": .json(try candidates()),
      "GET dive/\(survivor)": .json(
        try KitFixture.text("dive-detail").replacingOccurrences(
          of: "9c890a72-f1cb-5eef-ae82-3ed803b61f17", with: survivor)),
    ])
    let model = DiveDetailModel(session: session, diveUUID: diveID)
    await model.load()

    await model.merged(result)
    #expect(model.diveUUID == result.dive.uuid)
    #expect(model.dive?.uuid == result.dive.uuid)
    #expect(model.notice == "2 dives merged. They are now dive #15.")
    #expect(!model.offersMerge)
  }

  @Test func aMergeThisDiveSurvivedReadsItAgainInPlace() async throws {
    let result = try APICoding.decoder().decode(
      DiveMergeResult.self,
      from: Data(
        try KitFixture.text("dive-merge-result").replacingOccurrences(
          of: "01a24055-bfba-7c52-acfb-95312f8430f9", with: wire
        ).utf8))
    let answers = Mutex(0)
    let candidates = try candidates()
    let dive = try KitFixture.text("dive-two-recordings")
    let transport = StubTransport { request in
      switch StubTransport.routeKey(request) {
      case "GET dive/\(self.wire)":
        answers.withLock { $0 += 1 }
        return .json(dive)
      case "GET dive/\(self.wire)/merge-candidates": return .json(candidates)
      default: return .json(#"{"detail":"Not Found"}"#, status: 404)
      }
    }
    let model = DiveDetailModel(session: Session.stub(transport: transport), diveUUID: diveID)
    await model.load()

    await model.merged(result)
    #expect(answers.withLock { $0 } == 2)
    #expect(model.diveUUID == diveID)
    #expect(model.notice == "2 dives merged. They are now dive #15.")
    // Read again with the dives around it, which the fake server still lists.
    #expect(model.offersMerge)
  }

  @Test func steppingToAnotherDiveClearsTheMergeAndTheNotice() async throws {
    let other = UUID(uuidString: "9c890a72-f1cb-5eef-ae82-3ed803b61f17")!
    let kept = try candidates().replacingOccurrences(
      of: #""merge_suggested": true"#, with: #""merge_suggested": false"#)
    let (session, _) = try session([
      "GET dive/\(wire)/merge-candidates": .json(try candidates()),
      "POST dive/\(wire)/keep-separate": .json(kept),
      "GET dive/\(other.uuidString.lowercased())": .json(try KitFixture.text("dive-detail")),
    ])
    let model = DiveDetailModel(session: session, diveUUID: diveID)
    await model.load()
    await model.keepSeparate()

    await model.show(other)
    #expect(model.notice == nil)
    #expect(model.mergeCandidates == nil)
  }
}
