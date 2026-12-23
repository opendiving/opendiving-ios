import Foundation
import Testing

@testable import OpenDivingKit

/// A course's head and information card say what the web's say, and its card does too but for
/// the status a completed course leaves off.
struct CourseContentTests {
  /// `course.json` with `changes` laid over it.
  private func course(_ changes: [String: Any] = [:]) throws -> CourseRead {
    var object =
      try JSONSerialization.jsonObject(with: KitFixture.data("course")) as! [String: Any]
    for (key, value) in changes { object[key] = value }
    let data = try JSONSerialization.data(withJSONObject: object)
    return try APICoding.decoder().decode(CourseRead.self, from: data)
  }

  @Test func theCardNamesTheDatesAndTheAgency() throws {
    let card = PlainCardContent.course(try course())
    #expect(card.title == "Solo Diver")
    #expect(card.facts.map(\.text) == ["Sep 24 - Sep 25, 2025", "SDI"])
    #expect(card.figures.isEmpty)
  }

  @Test func theCardWearsTheStatusOnlyOfACourseNotCompleted() throws {
    #expect(PlainCardContent.course(try course()).badges.isEmpty)
    #expect(
      PlainCardContent.course(try course(["status": "in_progress"])).badges
        == [Badge("In progress", style: .outline)])
  }

  @Test func theCardLeavesOutWhatTheCourseLacks() throws {
    let card = PlainCardContent.course(
      try course(["agency": NSNull(), "start_date": NSNull(), "end_date": NSNull()]))
    #expect(card.facts.isEmpty)
    let other = PlainCardContent.course(
      try course(["agency": "other", "agency_other": "Cave Federation", "end_date": NSNull()]))
    #expect(other.facts.map(\.text) == ["Sep 24, 2025", "Cave Federation"])
  }

  @Test func eachStatusWearsTheWebsVariant() {
    let styles = [
      "completed", "incomplete", "provisional", "not_passed", "planned", "in_progress",
      "deferred",
    ].map { CoursePageContent.statusBadge($0) }
    #expect(
      styles == [
        Badge("Completed", style: .primary), Badge("Incomplete", style: .warning),
        Badge("Provisional", style: .warning), Badge("Not passed", style: .destructive),
        Badge("Planned", style: .outline), Badge("In progress", style: .outline),
        Badge("Deferred", style: .outline),
      ])
  }

  @Test func theHeadSaysTheDatesTheAgencyAndTheStatus() throws {
    let hero = CoursePageContent.hero(try course())
    #expect(hero.title == "Solo Diver")
    #expect(hero.facts.map(\.text) == ["Sep 24 - Sep 25, 2025", "SDI", "Completed"])
    #expect(hero.figures.isEmpty)
    #expect(hero.points.isEmpty)
  }

  @Test func theInformationNamesWhatThePhoneHoldsAndLeavesOutTheRest() throws {
    let instructor = UUID(uuidString: "01a0e2ed-1be6-72f8-8057-0b0caa945758")!
    let student = UUID(uuidString: "01a0e2ed-1be6-72f8-8057-0b0caa945759")!
    let centre = UUID(uuidString: "01a0d9e9-bdd0-793a-829f-5dc90613f84f")!
    let read = try course([
      "people": [
        ["person_uuid": instructor.uuidString.lowercased(), "role": "instructor"],
        ["person_uuid": student.uuidString.lowercased(), "role": "student"],
      ],
      "notes": "Line drills.",
    ])

    let unknown = CoursePageContent.information(
      read, people: [:], personLookups: [], contactLookups: [])
    #expect(unknown.diveCenter == nil)
    #expect(unknown.instructor == nil)
    #expect(unknown.people.isEmpty)
    #expect(unknown.instructorNumber == "00000")
    #expect(unknown.notes == "Line drills.")

    let person = try KitFixture.decode(PersonRead.self, "person")
    let known = CoursePageContent.information(
      read, people: [instructor: person],
      personLookups: [PersonLookupItem(ref: .server(student), name: "Sam Lee")],
      contactLookups: [ContactLookupItem(ref: .server(centre), name: "Example Dive Centre")])
    #expect(known.diveCenter == "Example Dive Centre")
    #expect(known.instructor == PersonRowContent(uuid: instructor, name: "Dana Reyes"))
    // The people under the instructor come from the session's table alone, as a dive's do.
    #expect(known.people.isEmpty)

    let both = CoursePageContent.information(
      read, people: [instructor: person, student: person], personLookups: [],
      contactLookups: [])
    #expect(both.people.map(\.role) == ["Student"])
  }

  @Test func aConnectedInstructorCarriesTheirUsernameAndPicture() throws {
    let page = try KitFixture.decode(PaginatedListResponse<PersonRead>.self, "people-page")
    let people = Dictionary(uniqueKeysWithValues: page.data.map { ($0.uuid, $0) })
    let ana = try #require(UUID(uuidString: "01a0e2ed-1be1-7142-996d-0639721e344d"))
    let read = try course([
      "people": [["person_uuid": ana.uuidString.lowercased(), "role": "instructor"]]
    ])

    let info = CoursePageContent.information(
      read, people: people, personLookups: [], contactLookups: [])
    #expect(
      info.instructor
        == PersonRowContent(
          uuid: ana, name: "Ana Diaz", username: "ana",
          picture: ConnectedPicture(
            source: .person(ana),
            version: "b5bb9d8014a0f9b1d61e21e796d78dccdf1352f23cd32812f4850b878ae4944c")))

    // Named by the lookups alone, the instructor has no account to show.
    let looked = CoursePageContent.information(
      read, people: [:], personLookups: [PersonLookupItem(ref: .server(ana), name: "Ana Diaz")],
      contactLookups: [])
    #expect(looked.instructor == PersonRowContent(uuid: ana, name: "Ana Diaz"))
  }

  @Test func blankFieldsHaveNoRow() throws {
    let info = CoursePageContent.information(
      try course(["instructor_number": "", "notes": ""]), people: [:], personLookups: [],
      contactLookups: [])
    #expect(info.instructorNumber == nil)
    #expect(info.notes == nil)
  }

  @Test func theFirstInstructorIsSplitOffWhereverTheyStand() {
    let people = [
      PersonReference(person: .server(UUID()), role: "student"),
      PersonReference(person: .server(UUID()), role: "instructor"),
      PersonReference(person: .server(UUID()), role: "instructor"),
    ]
    let split = people.splittingInstructor()
    #expect(split.instructor == people[1])
    #expect(split.others == [people[0], people[2]])
    #expect([people[0]].splittingInstructor().instructor == nil)
  }
}
