import Foundation
import Testing

@testable import OpenDivingKit

/// The request each queued write is sent as.
struct OutboxRequestTests {
  private let record = RecordRef.server(UUID(uuidString: "01A14B2E-0C3D-7A10-9F00-AA2B3C4D5E6F")!)
  private let wire = "01a14b2e-0c3d-7a10-9f00-aa2b3c4d5e6f"

  private func dive() throws -> DiveCreate {
    try APICoding.decoder().decode(DiveCreate.self, from: KitFixture.data("request-dive-create"))
  }

  private func route(_ operation: OutboxOperation) throws -> String {
    let request = try operation.request()
    return request.method + " " + request.path
  }

  private func json(_ operation: OutboxOperation) throws -> JSONValue {
    try JSONValue.parse(try #require(try operation.request().body))
  }

  @Test func everyCreateIsAPost() throws {
    #expect(try route(.createDive(dive())) == "POST dive")
    #expect(try route(.createDiveSite(DiveSiteCreate(name: "Site"))) == "POST dive-site")
    #expect(try route(.createPerson(PersonCreate(name: "Person"))) == "POST person")
    #expect(try route(.createTrip(TripCreate(name: "Trip"))) == "POST trip")
    #expect(try route(.createCourse(CourseCreate(name: "Course"))) == "POST course")
    #expect(try route(.createContact(ContactCreate(name: "Contact"))) == "POST contact")
    #expect(try route(.createGearItem(GearItemCreate(name: "Item"))) == "POST gear-item")
    #expect(try route(.createGearSet(GearSetCreate(name: "Set"))) == "POST gear-set")
    #expect(try route(.createDiveDraft(DiveDraftWrite())) == "POST dive-draft")
    #expect(try route(.logDive(fromDraft: record, dive())) == "POST dive-draft/\(wire)/dive")
    #expect(
      try json(.createDive(dive())) == JSONValue.parse(KitFixture.data("request-dive-create")))
  }

  @Test func anUpdateSendsOnlyWhatItSets() throws {
    var update = DiveUpdate()
    update.notes = "Edited."
    update.trip = .null
    #expect(try route(.updateDive(record, update)) == "PATCH dive/\(wire)")
    #expect(
      try json(.updateDive(record, update))
        == JSONValue.parse(Data(#"{"notes":"Edited.","trip_uuid":null}"#.utf8)))

    let set = OutboxOperation.updateGearSet(record, GearSetUpdate(weight: .null))
    #expect(try route(set) == "PATCH gear-set/\(wire)")
    #expect(try json(set) == JSONValue.parse(Data(#"{"weight":null}"#.utf8)))
  }

  @Test func aDraftIsReplacedWholeAndDeletedWithNoBody() throws {
    let replace = OutboxOperation.updateDiveDraft(record, DiveDraftWrite())
    #expect(try route(replace) == "PATCH dive-draft/\(wire)")
    #expect(
      try json(replace) == JSONValue.parse(Data(#"{"gear_set_uuid":null,"values":{}}"#.utf8)))
    #expect(try route(.deleteDiveDraft(record)) == "DELETE dive-draft/\(wire)")
    #expect(try OutboxOperation.deleteDiveDraft(record).request().body == nil)
  }

  @Test func aLocalRecordIsNeverPutOnTheWire() throws {
    var dive = try self.dive()
    dive.diveSites.append(.local(UUID()))
    #expect(throws: LocalRefOnTheWire.self) { try OutboxOperation.createDive(dive).request() }
    #expect(throws: LocalRefOnTheWire.self) {
      try OutboxOperation.deleteTrip(.local(UUID())).request()
    }
  }
}
