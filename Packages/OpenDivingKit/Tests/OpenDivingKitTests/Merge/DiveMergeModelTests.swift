import Foundation
import Testing

@testable import OpenDivingKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// The merge sheet over two dives five minutes apart, the earlier of which survives.
@MainActor
struct DiveMergeModelTests {
  private let survivor = UUID(uuidString: "01a24055-bfba-7c52-acfb-95312f8430f9")!
  private let absorbed = UUID(uuidString: "01a24055-bfbb-7afd-8e10-a7c4c7b2ccc0")!

  private func candidates() throws -> DiveMergeCandidates {
    try KitFixture.decode(DiveMergeCandidates.self, "dive-merge-candidates-kept-separate")
  }

  /// A phone signed in to a server that answers the merge with `merge`, holding both dives.
  private func world(merge: StubTransport.Response) async throws -> OutboxWorld {
    let world = try OutboxWorld()
    try await world.load()
    for uuid in [survivor, absorbed] {
      await DiveDetailModel(session: world.session, diveUUID: uuid).load()
    }
    world.server.override { request, _ in request.route == "POST dives/merge" ? merge : nil }
    return world
  }

  @Test func opensOnlyOverADiveAmongTheRows() throws {
    let session = Session.stub(transport: StubTransport(routes: [:]))
    #expect(
      DiveMergeModel(session: session, candidates: try candidates(), diveUUID: absorbed) != nil)
    #expect(DiveMergeModel(session: session, candidates: try candidates(), diveUUID: UUID()) == nil)
  }

  @Test func mergesTheCheckedDivesInOneRequestAndForgetsTheAbsorbedOne() async throws {
    let world = try await world(merge: .json(try KitFixture.text("dive-merge-result")))
    #expect(world.cacheA.dive(absorbed) != nil)
    let model = try #require(
      DiveMergeModel(session: world.session, candidates: try candidates(), diveUUID: absorbed))
    #expect(model.span == DiveMergeSpan(first: 0, last: 1))
    #expect(model.canMerge)

    let result = await model.merge()
    #expect(result?.dive.uuid == survivor)
    let sent = try #require(world.server.writes.last)
    #expect(sent.route == "POST dives/merge")
    #expect(
      sent.json["dive_uuids"] as? [String] == [APIClient.wire(survivor), APIClient.wire(absorbed)])
    #expect(world.cacheA.dive(absorbed) == nil)
    // The survivor's copy is the merge's, whose time in the water spans both pieces.
    #expect(world.cacheA.dive(survivor)?.value.dive.submergedTime == 2280)
    let hub = OutboxHub.hub(
      for: world.session.store.directory(for: OutboxServer.origin, account: OutboxServer.accountA))
    #expect(hub.deleted[absorbed] != nil)
    #expect(model.mergeError == nil)
  }

  @Test func aRefusedMergeSaysWhyAndChangesNothing() async throws {
    let world = try await world(
      merge: .json(#"{"detail":"Dive 16 was entered by hand."}"#, status: 422))
    let model = try #require(
      DiveMergeModel(session: world.session, candidates: try candidates(), diveUUID: absorbed))
    #expect(await model.merge() == nil)
    #expect(model.mergeError == "Dive 16 was entered by hand.")
    #expect(model.span == DiveMergeSpan(first: 0, last: 1))
    #expect(world.cacheA.dive(absorbed) != nil)
  }

  @Test func oneCheckedDiveCannotBeMerged() async throws {
    let session = Session.stub(transport: StubTransport(routes: [:]))
    let model = try #require(
      DiveMergeModel(session: session, candidates: try candidates(), diveUUID: absorbed))
    model.toggle(survivor)
    #expect(model.span == DiveMergeSpan(first: 1, last: 1))
    #expect(!model.canMerge)
    #expect(model.consequences == nil)
    #expect(await model.merge() == nil)
    // The dive the sheet was opened from never leaves.
    model.toggle(absorbed)
    #expect(model.span == DiveMergeSpan(first: 1, last: 1))
  }
}
