import Foundation
import Testing

@testable import OpenDivingKit

/// What a queued write's page lists: an update against the phone's copy, a create naming the
/// records it points at, and a delete that sends nothing.
@MainActor
struct QueuedWriteChangesTests {
  @Test func anUpdateListsWhatItSendsBesideThePhonesCopy() async throws {
    let world = try OutboxWorld()
    try await world.load()
    let read = try APICoding.decoder().decode(
      DiveReadWithMixtures.self, from: KitFixture.data("dive-detail"))
    world.cacheA.writeDive(AccountCache.Dive(dive: read), fetchedAt: Date())
    world.offline()
    let model = world.outbox()
    var update = DiveUpdate()
    update.notes = "Turtle at the wall"
    update.maxDepth = .value(32)
    update.weather = .null
    let item = try model.queue(.updateDive(.server(read.dive.uuid), update))
    await model.settled()

    let changes = model.changes(item)
    #expect(changes.note == nil)
    #expect(changes.rows.map(\.label) == ["Notes", "Maximum depth", "Weather"])
    let depth = try #require(changes.rows.first { $0.label == "Maximum depth" })
    #expect(depth.before == UnitFormat.depth(try #require(read.dive.maxDepth), .metric))
    #expect(depth.after == UnitFormat.depth(32, .metric))
    #expect(depth.spoken == "Maximum depth, was \(depth.before!), becomes \(depth.after)")
    #expect(changes.rows.last?.after == QueuedWriteChanges.empty)
    #expect(changes.rows.last?.spoken.hasSuffix(", becomes empty") == true)
  }

  @Test func aWriteHeldBehindARefusedCreateStillNamesIt() async throws {
    let world = try OutboxWorld()
    try await world.load()
    world.server.override { request, _ in
      request.route == "POST dive-site" ? .status(422, "Taken") : nil
    }
    let model = world.outbox()
    let site = try model.queue(.createDiveSite(DiveSiteCreate(name: "Blue Hole")))
    await model.settled()
    #expect(model.item(site.id)?.isFailed == true)
    let dive = try model.queue(.createDive(Bodies.dive(sites: [try #require(site.creates)])))
    await model.settled()

    let rows = model.changes(try #require(model.item(dive.id))).rows
    #expect(rows.first { $0.label == "Dive site(s)" }?.after == "Blue Hole")
  }

  @Test func aDraftsDiveTypeReadsAsTheDiveFormsWord() {
    var values = DiveDraftValues()
    values.type = "closed_circuit"
    let changes = QueuedWriteChanges(
      .createDiveDraft(DiveDraftWrite(values: values)), copy: nil, names: [:], units: .metric)
    let type = changes.rows.first { $0.label == "Dive type" }
    #expect(type?.after == VocabularyLabels.diveType("closed_circuit"))
    #expect(type?.after != "closed_circuit")
  }

  @Test func aMovedDiveNamesItsTripOnBothSides() async throws {
    let world = try OutboxWorld()
    try await world.load()
    let (from, to) = (UUID(), UUID())
    var object =
      try JSONSerialization.jsonObject(with: KitFixture.data("dive-detail")) as? [String: Any]
      ?? [:]
    object["trip_uuid"] = from.uuidString.lowercased()
    let read = try APICoding.decoder().decode(
      DiveReadWithMixtures.self, from: JSONSerialization.data(withJSONObject: object))
    world.cacheA.writeDive(AccountCache.Dive(dive: read), fetchedAt: Date())
    world.cacheA.writeLookup(
      [
        TripLookupItem(ref: .server(from), name: "Dahab"),
        TripLookupItem(ref: .server(to), name: "Sinai"),
      ],
      table: .trips)
    world.offline()
    let model = world.outbox()
    var update = DiveUpdate()
    update.trip = .value(.server(to))
    let item = try model.queue(.updateDive(.server(read.dive.uuid), update))
    await model.settled()

    let trip = try #require(model.changes(item).rows.first { $0.label == "Trip" })
    #expect(trip.before == "Dahab")
    #expect(trip.after == "Sinai")
  }

  @Test func aCreateNamesTheRecordsItPointsAt() async throws {
    let world = try OutboxWorld()
    try await world.load()
    world.offline()
    let model = world.outbox()
    let site = try model.queue(.createDiveSite(DiveSiteCreate(name: "Blue Hole")))
    let dive = try model.queue(.createDive(Bodies.dive(sites: [try #require(site.creates)])))
    await model.settled()

    let changes = model.changes(dive)
    let rows = Dictionary(uniqueKeysWithValues: changes.rows.map { ($0.label, $0) })
    #expect(rows["Dive site(s)"]?.after == "Blue Hole")
    #expect(rows["Dive site(s)"]?.spoken == "Dive site(s), was empty, becomes Blue Hole")
    #expect(rows["Dive time"]?.after == DateText.minutes(seconds: 3000))
    #expect(rows["Dive number"]?.after == "1")
    #expect(changes.rows.allSatisfy { $0.before == QueuedWriteChanges.empty })
  }

  @Test func anUpdateThePhoneKeepsNoCopyOfClaimsNothingAboutBefore() async throws {
    let world = try OutboxWorld()
    try await world.load()
    world.offline()
    let model = world.outbox()
    let item = try model.queue(.updateTrip(.server(UUID()), TripUpdate(name: "Sinai")))
    await model.settled()

    let rows = model.changes(item).rows
    #expect(rows.map(\.after) == ["Sinai"])
    #expect(rows.allSatisfy { $0.before == nil && !$0.changes })
    #expect(rows.first?.spoken == "Name, Sinai")
  }

  @Test func aSitesPositionKeepsEveryDigit() async throws {
    let world = try OutboxWorld()
    try await world.load()
    world.offline()
    let model = world.outbox()
    let item = try model.queue(
      .createDiveSite(DiveSiteCreate(name: "Canyon", latitude: 28.5734, longitude: 34.5168)))
    await model.settled()

    let rows = Dictionary(uniqueKeysWithValues: model.changes(item).rows.map { ($0.label, $0) })
    #expect(rows["Latitude"]?.after == "28.5734")
    #expect(rows["Longitude"]?.after == "34.5168")
  }

  @Test func aDeleteSaysWhatItDoes() async throws {
    let world = try OutboxWorld()
    try await world.load()
    world.offline()
    let model = world.outbox()
    let item = try model.queue(.deleteTrip(.server(UUID())))
    await model.settled()

    let changes = model.changes(item)
    #expect(changes.rows.isEmpty)
    #expect(changes.note == "Deletes it from the server. Nothing else is sent.")
  }
}
