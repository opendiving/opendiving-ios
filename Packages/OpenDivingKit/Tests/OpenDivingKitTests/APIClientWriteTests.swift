import Foundation
import OpenDivingKit
import Synchronization
import Testing

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

struct APIClientWriteTests {
  private let key = UUID()
  private let uuid = UUID(uuidString: "01A14B2E-0C3D-7A10-9F00-AA2B3C4D5E6F")!

  /// A harness answering every route from `routes`, by `"METHOD path"`.
  private func harness(_ routes: [String: StubTransport.Response]) -> ClientHarness {
    ClientHarness(accessToken: "live") { request in
      routes[request.route] ?? .json(#"{"detail":"Not Found"}"#, status: 404)
    }
  }

  @Test func withdrawingAProposalIsADeleteWithNoBodyAndAConflictKeepsItsSentence() async throws {
    let wire = uuid.uuidString.lowercased()
    let harness = harness([
      "DELETE dive-site-proposal/\(wire)": .json(#"{"message":"Proposal withdrawn"}"#)
    ])
    try await harness.client.withdrawDiveSiteProposal(uuid)
    let request = try #require(harness.transport.requests.first)
    #expect(request.route == "DELETE dive-site-proposal/\(wire)")
    #expect(request.httpBody == nil)

    let refused = self.harness([
      "DELETE dive-site-proposal/\(wire)": .json(#"{"detail":"Already decided."}"#, status: 409)
    ])
    await #expect(throws: APIError.http(status: 409, message: "Already decided.")) {
      try await refused.client.withdrawDiveSiteProposal(uuid)
    }
  }

  @Test func proposingIsAPostWithNoKeyAndAnsweredWithTheProposal() async throws {
    let wire = uuid.uuidString.lowercased()
    let page = try KitFixture.decode(
      PaginatedListResponse<DiveSiteProposalRead>.self, "dive-site-proposals-page")
    let row = try APICoding.encoder().encode(try #require(page.data.first))
    let harness = harness([
      "POST dive-site/\(wire)/proposals": .json(String(decoding: row, as: UTF8.self), status: 201)
    ])
    let body = DiveSiteProposalCreate(attestation: CommonsAttestations.newSite, message: "Hello")
    let proposal = try await harness.client.proposeDiveSite(uuid, body)
    #expect(proposal == page.data.first)
    let request = try #require(harness.transport.requests.first)
    #expect(request.idempotencyKey == nil)
    let sent = try JSONValue.parse(try #require(request.httpBody))
    #expect(sent.keys.sorted() == ["attestation", "message"])
  }

  @Test func replacingNamesTheRecordAndIsAnsweredWithIt() async throws {
    let wire = uuid.uuidString.lowercased()
    let record = UUID(uuidString: "01a14b2e-0c3d-7a10-9f00-4b2b3c4d5e6f")!
    let harness = harness([
      "POST dive-site/\(wire)/replace": .json(try KitFixture.text("dive-site-commons"))
    ])
    _ = try await harness.client.replaceDiveSite(uuid, with: record)
    let body = try #require(harness.transport.requests.first?.httpBody)
    #expect(
      try JSONValue.parse(body)["commons_site_uuid"] == .string(record.uuidString.lowercased()))
  }

  @Test func theMatchesAreAPlainList() async throws {
    let wire = uuid.uuidString.lowercased()
    let harness = harness([
      "GET dive-site/\(wire)/commons-matches": .json(
        try KitFixture.text("dive-site-commons-matches"))
    ])
    #expect(try await harness.client.diveSiteCommonsMatches(uuid).count == 2)
  }

  @Test func theProposalsAreAPagedRead() async throws {
    let harness = harness([
      "GET dive-site-proposals": .json(try KitFixture.text("dive-site-proposals-page"))
    ])
    let page = try await harness.client.diveSiteProposals(page: 2, itemsPerPage: 10)
    #expect(page.data.count == 4)
    let query = try #require(harness.transport.requests.first?.url?.query)
    #expect(query.contains("page=2"))
    #expect(query.contains("items_per_page=10"))
    #expect(!query.contains("status"))
  }

  @Test func theProposalsAskForTheStatusTheyAreFilteredTo() async throws {
    let harness = harness([
      "GET dive-site-proposals": .json(try KitFixture.text("dive-site-proposals-page"))
    ])
    _ = try await harness.client.diveSiteProposals(
      status: DiveSiteProposalStatus.declined, page: 1)
    let query = try #require(harness.transport.requests.first?.url?.query)
    #expect(query.contains("status=declined"))
  }

  @Test func aCreateRetriedAfterALostReplyIsTheSameRequest() async throws {
    let attempts = Mutex(0)
    let person = try KitFixture.text("people-page").firstItem
    let harness = ClientHarness(accessToken: "live") { _ in
      let attempt = attempts.withLock { count in
        count += 1
        return count
      }
      if attempt == 1 { throw URLError(.networkConnectionLost) }
      return .json(person, status: 201)
    }
    let create = PersonCreate(name: "Person")
    await #expect(throws: APIError.self) {
      try await harness.client.createPerson(create, idempotencyKey: key)
    }
    _ = try await harness.client.createPerson(create, idempotencyKey: key)
    let requests = harness.transport.requests
    #expect(requests.count == 2)
    #expect(
      requests.map(\.idempotencyKey) == Array(repeating: key.uuidString.lowercased(), count: 2))
    #expect(requests[0].httpBody == requests[1].httpBody)
  }

  @Test func theDraftsAreRead() async throws {
    let wire = uuid.uuidString.lowercased()
    let harness = harness([
      "GET dive-drafts": .json(try KitFixture.text("dive-drafts-page")),
      "GET dive-draft/\(wire)": .json(try KitFixture.text("dive-draft")),
    ])
    #expect(try await harness.client.diveDrafts(page: 1).data.count == 1)
    #expect(try await harness.client.diveDraft(uuid).values.waterType == "salt")
    #expect(
      harness.transport.requests.first?.url?.query == "page=1&items_per_page=50")
  }

  @Test(arguments: [409, 413, 422, 429])
  func aRefusalIsTheStatusAndTheAPIsSentence(status: Int) async throws {
    let body =
      status == 422
      ? try KitFixture.text("error-validation") : #"{"detail":"The server's sentence."}"#
    let harness = ClientHarness(accessToken: "live") { _ in .json(body, status: status) }
    let sentence =
      status == 422 ? "Input should be greater than or equal to 0" : "The server's sentence."
    await #expect(throws: APIError.http(status: status, message: sentence)) {
      try await harness.client.createPerson(PersonCreate(name: "P"), idempotencyKey: key)
    }
  }

  @Test func lookupsSendTheirSearchTheirDateAndTheirNarrowing() async throws {
    let harness = ClientHarness(accessToken: "live") { _ in .emptyPage }
    let until = try #require(DiveTimestamp(wireValue: "2026-09-14T09:12:00+03:00"))
    _ = try await harness.client.lookupDiveSites(
      search: "wall", until: until, uuids: [uuid], page: 2)
    _ = try await harness.client.lookupGearItems(type: "cylinder", page: 1)
    _ = try await harness.client.lookupTrips(page: 1)
    _ = try await harness.client.lookupPeople(search: "", page: 1)
    _ = try await harness.client.lookupCourses(page: 1)
    _ = try await harness.client.lookupContacts(until: until, page: 1)
    _ = try await harness.client.gearSets(page: 1)
    let requests = harness.transport.requests
    #expect(
      requests.map(\.route) == [
        "GET dive-sites/lookup", "GET gear-items/lookup", "GET trips/lookup", "GET people/lookup",
        "GET courses/lookup", "GET contacts/lookup", "GET gear-sets",
      ])
    #expect(
      requests[0].url?.query
        == "page=2&items_per_page=50&search=wall&until=2026-09-14T09:12:00%2B03:00&uuid="
        + uuid.uuidString.lowercased())
    #expect(requests[1].url?.query == "page=1&items_per_page=50&type=cylinder")
    #expect(requests[3].url?.query == "page=1&items_per_page=50")
  }

  @Test func theFormsReads() async throws {
    let harness = harness([
      "GET dives/next-number": .json(try KitFixture.text("dive-number-suggestion")),
      "GET dives/recent-volumes": .json(try KitFixture.text("recent-volumes")),
      "GET user/species/suggest": .json(try KitFixture.text("species-suggest")),
      "POST species/resolve": .json(try KitFixture.text("species")),
      "GET user/storage": .json(try KitFixture.text("storage")),
    ])
    let start = try #require(DiveTimestamp(wireValue: "2026-09-14T09:12:00-04:30"))
    #expect(try await harness.client.nextDiveNumber(startTime: start).diveNumber == 215)
    #expect(try await harness.client.recentVolumes().volumes.count == 3)
    let site = UUID()
    let seen = UUID()
    _ = try await harness.client.speciesSuggest(
      query: "clown", diveSiteUUIDs: [site], excluding: [seen])
    _ = try await harness.client.speciesResolve(aphiaID: 278_400)
    _ = try await harness.client.storage()
    let requests = harness.transport.requests
    #expect(requests[0].url?.query == "start_time=2026-09-14T09:12:00-04:30")
    #expect(requests[1].url?.query == nil)
    #expect(
      requests[2].url?.query
        == "q=clown&dive_site_uuid=\(site.uuidString.lowercased())"
        + "&exclude_species_uuid=\(seen.uuidString.lowercased())")
    #expect(requests[3].json == (try JSONValue.parse(Data(#"{"aphia_id":278400}"#.utf8))))
  }

  @Test func aReverseGeocodeTellsNamelessFromUnknown() async throws {
    let place = try KitFixture.text("geocode-search")
    let answer = Mutex(StubTransport.Response(status: 204))
    let harness = ClientHarness(accessToken: "live") { _ in answer.withLock { $0 } }
    #expect(try await harness.client.geocodeReverse(latitude: 28.5, longitude: 34.5) == .nameless)
    answer.withLock { $0 = .json("null") }
    #expect(try await harness.client.geocodeReverse(latitude: 28.5, longitude: 34.5) == .unknown)
    answer.withLock { $0 = .json(place.firstElement) }
    guard
      case .named(let result) = try await harness.client.geocodeReverse(
        latitude: 28.5, longitude: 34.5)
    else {
      Issue.record("Expected a place")
      return
    }
    #expect(result.name == "Dahab")
    #expect(harness.transport.requests.first?.url?.query == "lat=28.5&lon=34.5")
  }

  @Test func placeSearchAndCommonsSearch() async throws {
    let harness = harness([
      "GET geocode/search": .json(try KitFixture.text("geocode-search")),
      "GET dive-sites/lookup": .json(try KitFixture.text("lookup-dive-sites")),
    ])
    #expect(try await harness.client.geocodeSearch(query: "dahab").count == 1)
    _ = try await harness.client.lookupDiveSites(search: "thistle", page: 1)
    _ = try await harness.client.lookupDiveSites(
      search: "thistle", near: DeviceLocation(latitude: 27.8, longitude: 33.9), commonsOnly: true,
      page: 1, itemsPerPage: 10)
    let queries = harness.transport.requests.map { $0.url?.query }
    #expect(
      queries == [
        "q=dahab", "page=1&items_per_page=50&search=thistle",
        "page=1&items_per_page=10&search=thistle&latitude=27.8&longitude=33.9&commons_only=true",
      ])
  }
}

extension String {
  /// The first object of a page fixture's `data`, as its text.
  fileprivate var firstItem: String {
    let page = try! JSONSerialization.jsonObject(with: Data(utf8)) as! [String: Any]
    let first = (page["data"] as! [Any])[0]
    return String(decoding: try! JSONSerialization.data(withJSONObject: first), as: UTF8.self)
  }

  /// The first element of an array fixture, as its text.
  fileprivate var firstElement: String {
    let first = (try! JSONSerialization.jsonObject(with: Data(utf8)) as! [Any])[0]
    return String(decoding: try! JSONSerialization.data(withJSONObject: first), as: UTF8.self)
  }
}
