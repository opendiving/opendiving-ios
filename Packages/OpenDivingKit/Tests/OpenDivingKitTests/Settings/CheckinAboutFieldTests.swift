import Testing

@testable import OpenDivingKit

struct CheckinAboutFieldTests {
  @Test func aBlankDetailShowsNothingAndAFilledOneShowsAsSaved() {
    var draft = CheckinDetailsDraft()
    #expect(CheckinAboutField.allCases.allSatisfy { $0.shown(in: draft) == nil })

    draft.phone = "  +64 21 555 0100 "
    draft.email = " \n"
    draft.dateOfBirth = CalendarDate(year: 1988, month: 4, day: 12)
    #expect(CheckinAboutField.phone.shown(in: draft) == "+64 21 555 0100")
    #expect(CheckinAboutField.email.shown(in: draft) == nil)
    #expect(CheckinAboutField.dateOfBirth.shown(in: draft) == "Apr 12, 1988")
  }

  @Test func aBirthdayIsNeverRelative() {
    var draft = CheckinDetailsDraft()
    draft.dateOfBirth = .today()
    #expect(CheckinAboutField.dateOfBirth.shown(in: draft)?.contains("Today") == false)
  }

  @Test func eachRowNamesTheBoxItsRefusalIsShownUnder() {
    #expect(CheckinAboutField.allCases.map(\.field) == [.dateOfBirth, .phone, .email])
  }

  @Test func theSignInEmailIsComparedAsTheWebComparesIt() {
    #expect(CheckinDetailsDraft.email(" Diver@Example.com ", is: "diver@example.com"))
    #expect(!CheckinDetailsDraft.email("other@example.com", is: "diver@example.com"))
  }
}
