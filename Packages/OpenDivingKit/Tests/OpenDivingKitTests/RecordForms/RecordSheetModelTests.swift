import Foundation
import Testing

@testable import OpenDivingKit

/// A record sheet queues its create and hands back the ref to select; reopened on a refused
/// item, it shows the server's sentence and re-queues the same item.
@MainActor
struct RecordSheetModelTests {
  @Test func savingQueuesTheCreateAndReturnsItsLocalRef() async throws {
    let world = try OutboxWorld()
    try await world.load()
    world.offline()
    let outbox = world.outbox()
    let sheet = RecordSheetModel(outbox: outbox, values: PersonFormValues(name: "Alex M."))

    let ref = try #require(sheet.save())
    #expect(ref.isLocal)
    #expect(outbox.items.map(\.creates) == [ref])
    #expect(outbox.items.first?.operation == .createPerson(PersonCreate(name: "Alex M.")))
    await outbox.settled()
  }

  @Test func anInvalidFormQueuesNothingAndSaysWhyOnceTried() async throws {
    let world = try OutboxWorld()
    try await world.load()
    world.offline()
    let outbox = world.outbox()
    let sheet = RecordSheetModel(outbox: outbox, values: GearItemFormValues())
    #expect(sheet.message("name") == nil)

    #expect(sheet.save() == nil)
    #expect(sheet.message("name") == "Gear name is required")
    #expect(outbox.items.isEmpty)
    sheet.values.name = "MK25 EVO"
    #expect(sheet.issues.isEmpty)
  }

  @Test func aBoxThatHoldsNoNumberHoldsTheSaveWhileTheOtherFieldsSayWhy() async throws {
    let world = try OutboxWorld()
    try await world.load()
    world.offline()
    let outbox = world.outbox()
    let sheet = RecordSheetModel(outbox: outbox, values: GearItemFormValues())
    #expect(!sheet.isChanged)
    sheet.unreadable = ["weight"]
    #expect(sheet.isChanged)

    #expect(sheet.save() == nil)
    #expect(sheet.message("name") == "Gear name is required")
    sheet.values.name = "MK25 EVO"
    #expect(sheet.save() == nil)
    #expect(outbox.items.isEmpty)

    sheet.unreadable = []
    #expect(sheet.save() != nil)
    await outbox.settled()
  }

  @Test func whatChangedIsJudgedAgainstWhatTheFormOpenedOn() async throws {
    let world = try OutboxWorld()
    try await world.load()
    world.offline()
    let outbox = world.outbox()
    let sheet = RecordSheetModel(outbox: outbox, values: PersonFormValues(name: "Alex M."))
    #expect(!sheet.isChanged)
    sheet.values.name = "Alex"
    #expect(sheet.isChanged)
    sheet.values.name = "Alex M."
    #expect(!sheet.isChanged)
  }

  @Test func aPersonNamedByTheServerSinceTheFormOpenedIsNoChange() async throws {
    let world = try OutboxWorld()
    try await world.load()
    world.offline()
    let outbox = world.outbox()
    let student = try #require(
      RecordSheetModel(outbox: outbox, values: PersonFormValues(name: "Sam")).save())
    let course = RecordSheetModel(
      outbox: outbox,
      values: CourseFormValues(name: "Nitrox", people: [PersonReference(person: student)]))

    world.online()
    outbox.syncNow()
    await outbox.settled()
    #expect(course.values.people.map(\.person) == [.server(world.server.created[0])])
    #expect(!course.isChanged)
  }

  @Test func aRefusedCreateReopensWithTheServersSentenceAndIsQueuedAgain() async throws {
    let world = try OutboxWorld()
    try await world.load()
    world.offline()
    let outbox = world.outbox()
    let first = RecordSheetModel(
      outbox: outbox, values: DiveSiteFormValues(name: "Canyon", latitude: "28,5", longitude: "34"))
    let ref = try #require(first.save())
    await outbox.settled()
    world.server.override { request, _ in
      request.route == "POST dive-site" ? .status(422, "A site of that name exists here.") : nil
    }
    outbox.syncNow()
    await outbox.settled()
    let item = try #require(outbox.items.first)
    #expect(item.isFailed)

    let reopened = RecordSheetModel(
      outbox: outbox, values: DiveSiteFormValues(), failedItem: item.id)
    #expect(reopened.isReopened)
    #expect(reopened.note == .warning("A site of that name exists here."))
    #expect(reopened.values.name == "Canyon")
    #expect(reopened.values.latitude == "28.5")
    reopened.values.name = "Canyon North"
    world.offline()
    #expect(reopened.save() == ref)
    #expect(outbox.items.map(\.id) == [item.id])
    #expect(outbox.items.first?.isPending == true)
    if case .createDiveSite(let body) = outbox.items.first?.operation {
      #expect(body.name == "Canyon North")
    } else {
      Issue.record("not a site create")
    }
    await outbox.settled()
  }

  @Test func anItemDiscardedWhileOpenIsNotQueuedAgain() async throws {
    let world = try OutboxWorld()
    try await world.load()
    world.offline()
    let outbox = world.outbox()
    let item = try outbox.queue(.createPerson(PersonCreate(name: "Sam")))
    let sheet = RecordSheetModel(outbox: outbox, values: PersonFormValues(), failedItem: item.id)
    outbox.discard(item.id)

    #expect(sheet.save() == nil)
    #expect(sheet.saveError == "This was discarded meanwhile, so nothing was saved.")
    #expect(outbox.items.isEmpty)
    await outbox.settled()
  }

  @Test func saveAsSetReplacesTheSetPicked() async throws {
    let world = try OutboxWorld()
    try await world.load()
    world.offline()
    let outbox = world.outbox()
    let set = RecordRef.server(UUID())
    let items = [RecordRef.server(UUID())]
    let sheet = RecordSheetModel(
      outbox: outbox,
      values: GearSetSaveValues(
        form: GearSetFormValues(name: "Warm water rec", items: items), target: set))

    #expect(sheet.save() == set)
    #expect(
      outbox.items.first?.operation
        == .updateGearSet(
          set, GearSetUpdate(name: "Warm water rec", weight: .null, gearItems: items)))
    await outbox.settled()
  }

  // MARK: Records made while the form is open

  @Test func peopleMadeFromTheFormAreNamedByTheServerOnceTheyLand() async throws {
    let world = try OutboxWorld()
    try await world.load()
    world.offline()
    let outbox = world.outbox()
    let course = RecordSheetModel(outbox: outbox, values: CourseFormValues(name: "Nitrox"))
    let student = try #require(
      RecordSheetModel(outbox: outbox, values: PersonFormValues(name: "Sam")).save())
    let instructor = try #require(
      RecordSheetModel(outbox: outbox, values: PersonFormValues(name: "Mo")).save())
    course.values.people = [PersonReference(person: student, role: "student")]
    course.values.instructor = instructor

    world.online()
    outbox.syncNow()
    await outbox.settled()
    #expect(
      course.values.people == [
        PersonReference(person: .server(world.server.created[0]), role: "student")
      ])
    #expect(course.values.instructor == .server(world.server.created[1]))
  }

  @Test func aPersonWhoseCreateIsDiscardedLeavesTheForm() async throws {
    let world = try OutboxWorld()
    try await world.load()
    world.offline()
    let outbox = world.outbox()
    let item = try outbox.queue(.createPerson(PersonCreate(name: "Sam")))
    let person = try #require(item.creates)
    let kept = RecordRef.server(UUID())
    let trip = RecordSheetModel(
      outbox: outbox,
      values: TripFormValues(
        name: "Red Sea",
        people: [
          PersonReference(person: kept, role: nil), PersonReference(person: person, role: nil),
        ]))

    outbox.discard(item.id)
    #expect(trip.values.people == [PersonReference(person: kept, role: nil)])
    await outbox.settled()
  }

  @Test func anEditOverAQueuedPersonHasNothingToSaveOnceTheyLand() async throws {
    let world = try OutboxWorld()
    try await world.load()
    world.offline()
    let outbox = world.outbox()
    let read = try KitFixture.decode(CourseRead.self, "course")
    let course = RecordRef.server(read.uuid)
    let person = try #require(try outbox.queue(.createPerson(PersonCreate(name: "Sam"))).creates)
    var update = CourseUpdate()
    update.people = [PersonReference(person: person, role: "student")]
    try outbox.queue(.updateCourse(course, update))
    let form = RecordSheetModel(
      outbox: outbox, editing: course, read: CourseFormValues(editing: read))
    #expect(form.values.people.map(\.person) == [person])

    world.online()
    outbox.syncNow()
    await outbox.settled()
    #expect(outbox.items.isEmpty)
    #expect(form.save() == course)
    #expect(outbox.items.isEmpty)
  }

  // MARK: Reopening

  @Test func everyFormReadsBackTheBodyItQueued() throws {
    let person = RecordRef.local(UUID())
    let contact = RecordRef.server(UUID())
    let place = LocationWrite(name: "Dahab, South Sinai, Egypt", latitude: 28.5, longitude: 34.5)
    let checks: [(any RecordSheetValues)] = [
      DiveSiteFormValues(
        name: "Blue Hole", otherNames: ["El Bells"], location: place, latitude: "28.5722",
        longitude: "-34.5372", depthFrom: 5, depthTo: 30, waterType: "salt", altitude: 0,
        entryTypes: ["shore"], tags: ["arch"],
        externalIds: [ExternalIdWrite(registry: "openstreetmap", identifier: "node/1")],
        notes: "Busy"),
      PersonFormValues(
        name: "Alex", email: "a@b.co", phone: "1",
        links: [WebLinkRow(url: "https://alex.example", label: "Blog")], notes: ""),
      TripFormValues(
        name: "Red Sea", parts: [TripPartFormValues(location: place, accommodation: contact)],
        people: [PersonReference(person: person, role: "buddy")],
        links: [WebLinkRow(url: "https://album.example/red-sea")], notes: "n"),
      CourseFormValues(
        name: "AOW", agency: "other", agencyOther: "FFESSM", status: "planned",
        instructor: person, instructorNumber: "42", contact: contact,
        people: [PersonReference(person: .server(UUID()), role: "student")],
        links: [WebLinkRow(url: "https://course.example", label: "Materials")]),
      ContactFormValues(
        name: "Blue Ocean", roles: ["dive_center"],
        links: [WebLinkRow(url: "https://blueocean.com"), WebLinkRow(url: "https://b.example")],
        city: "Dahab", country: "Egypt", latitude: "28.5", longitude: "34.5"),
      GearItemFormValues(
        name: "Tank", type: "cylinder", links: [WebLinkRow(url: "https://manual.example")],
        volume: 11.1, workingPressure: 232, material: "steel"),
      GearSetSaveValues(form: GearSetFormValues(name: "Set", weight: 6, items: [contact])),
      GearSetSaveValues(form: GearSetFormValues(name: "Set", items: [contact]), target: contact),
    ]
    for values in checks {
      #expect(try roundTrips(values))
    }
  }

  @Test func aTripQueuedWithNoPartsReopensWithOneToFillIn() throws {
    let values = try #require(
      TripFormValues(reopening: .createTrip(TripCreate(name: "Weekend"))))
    #expect(values.parts == [TripPartFormValues()])
  }

  @Test func aFormReopensOnlyAWriteOfItsOwnKind() {
    #expect(PersonFormValues(reopening: .createGearItem(GearItemCreate(name: "Fins"))) == nil)
  }

  private func roundTrips<Values: RecordSheetValues>(_ values: Values) throws -> Bool {
    let operation = try values.operation()
    guard let reopened = Values(reopening: operation) else { return false }
    return try reopened.operation() == operation
  }
}

/// What the sheets' controls do to the values.
struct RecordSheetEditsTests {
  @Test func aSiteTakesATagOnceInAnyCase() {
    var site = DiveSiteFormValues(name: "Canyon")
    site.addTag("  Wreck ")
    site.addTag("wreck")
    site.addTag(" ")
    #expect(site.tags == ["Wreck"])
    site.removeTag("Wreck")
    #expect(site.tags.isEmpty)
  }

  @Test func entryTypesAndRolesKeepTheOrderTicked() {
    var site = DiveSiteFormValues()
    site.setEntryType("boat", true)
    site.setEntryType("shore", true)
    site.setEntryType("boat", true)
    site.setEntryType("boat", false)
    #expect(site.entryTypes == ["shore"])
    var contact = ContactFormValues(roles: ["dive_center"])
    contact.setRole("accommodation", true)
    contact.setRole("dive_center", false)
    #expect(contact.roles == ["accommodation"])
  }

  @Test func anAltitudeIsWholeMetresAndALongNumberDoesNotTrap() {
    var site = DiveSiteFormValues(name: "Dead Sea")
    site.altitudeMeters = -430.4
    #expect(site.altitude == -430)
    site.altitudeMeters = 1e20
    #expect(site.altitude == 1_000_000_000)
    #expect(site.issues.contains { $0.field == "altitude" })
    site.altitudeMeters = nil
    #expect(site.altitude == nil)
  }

  @Test func aGearItemChangedFromACylinderDropsItsFacts() {
    var item = GearItemFormValues(
      name: "Tank", type: "cylinder", volume: 0, workingPressure: 232, material: "steel")
    item.setType("cylinder")
    #expect(item.volume == 0)
    item.setType("fins")
    #expect(item.volume == nil && item.workingPressure == nil && item.material == nil)
    #expect(item.issues.isEmpty)
  }

  @Test func aNamedPresetFillsOnlyTheFactsLeftEmpty() throws {
    let presets = VolumePresets.groups.flatMap(\.presets)
    let al80 = try #require(presets.first { $0.imperialName == "AL80" })
    let twelve = try #require(presets.first { $0.label == "12 L" })

    var empty = GearItemFormValues(name: "Tank", type: "cylinder")
    empty.pickVolume(al80)
    #expect(empty.volume == 11.1)
    #expect(empty.workingPressure == al80.workingPressure && empty.workingPressure != nil)
    #expect(empty.material == "aluminium")

    var typed = GearItemFormValues(
      name: "Tank", type: "cylinder", workingPressure: 232, material: "steel")
    typed.pickVolume(al80)
    #expect(typed.volume == 11.1 && typed.workingPressure == 232 && typed.material == "steel")

    var half = GearItemFormValues(name: "Tank", type: "cylinder", material: "carbon")
    half.pickVolume(al80)
    #expect(half.workingPressure == al80.workingPressure && half.material == "carbon")

    var metric = GearItemFormValues(name: "Tank", type: "cylinder", volume: 11.1)
    metric.pickVolume(twelve)
    #expect(metric == GearItemFormValues(name: "Tank", type: "cylinder", volume: 12))
  }

  @Test func aSecondPresetReplacesWhatTheFirstFilledAndNothingTheDiverSet() throws {
    let presets = VolumePresets.groups.flatMap(\.presets)
    let al80 = try #require(presets.first { $0.imperialName == "AL80" })
    let hp100 = try #require(presets.first { $0.imperialName == "HP100" })
    let twelve = try #require(presets.first { $0.label == "12 L" })

    var repicked = GearItemFormValues(name: "Tank", type: "cylinder")
    repicked.pickVolume(al80)
    repicked.pickVolume(hp100)
    #expect(repicked.volume == 12.9)
    #expect(repicked.workingPressure == hp100.workingPressure && repicked.material == "steel")
    repicked.pickVolume(twelve)
    #expect(repicked.volume == 12 && repicked.workingPressure == nil && repicked.material == nil)

    var edited = GearItemFormValues(name: "Tank", type: "cylinder")
    edited.pickVolume(al80)
    edited.workingPressure = 232
    edited.pickVolume(hp100)
    #expect(edited.workingPressure == 232 && edited.material == "steel")
    edited.pickVolume(twelve)
    #expect(edited.workingPressure == 232 && edited.material == nil)

    var retyped = GearItemFormValues(name: "Tank", type: "cylinder")
    retyped.pickVolume(al80)
    retyped.setType("fins")
    retyped.setType("cylinder")
    retyped.material = "aluminium"
    retyped.pickVolume(hp100)
    #expect(retyped.material == "aluminium" && retyped.workingPressure == hp100.workingPressure)
  }

  @Test func savingToAnExistingSetTakesItsNameAndANewSetStartsUnnamed() {
    let set = RecordRef.server(UUID())
    var values = GearSetSaveValues(form: GearSetFormValues(name: "Mine"))
    values.pickTarget(set, among: [GearSetRow(ref: set, name: "Warm water rec")])
    #expect(values.target == set)
    #expect(values.form.name == "Warm water rec")
    values.pickTarget(nil, among: [])
    #expect(values.target == nil)
    #expect(values.form.name == "")
  }
}
