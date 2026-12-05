import Foundation

/// The cached sheet as the Cards view draws it, every value already a string, section for
/// section as the web's `/checkin` reads; a section with nothing in it is an empty list.
public struct CheckinSheetContent: Hashable, Sendable {
  public let name: String
  /// Nil draws the portrait's placeholder.
  public let portrait: CheckinSheetFile?
  /// Date of birth, phone and email, under the name: each a value after its symbol, its label
  /// read to VoiceOver alone.
  public let about: [Fact]
  /// Dives logged, max depth and last dive.
  public let diving: [Figure]
  /// One group of rows per policy.
  public let insurance: [[Figure]]
  /// One group of rows per contact, in call order.
  public let emergencyContacts: [[Figure]]
  public let cards: [CheckinCardContent]

  /// `today` decides which cards read as expiring.
  public init(_ sheet: CheckinSheet, today: CalendarDate) {
    name = sheet.name
    portrait = sheet.portrait
    let details = sheet.details
    about = [
      Fact.detail(
        "Date of birth", details.dateOfBirth.map(CheckinAboutField.birthday),
        icon: CheckinAboutField.dateOfBirth.icon),
      Fact.detail("Phone", details.phone, icon: CheckinAboutField.phone.icon),
      Fact.detail("Email", details.email, icon: CheckinAboutField.email.icon),
    ].compactMap { $0 }
    diving = [
      Figure.row("Dives logged", String(sheet.totalDives)),
      Figure.row(
        "Max depth", UnitFormat.depth(sheet.maxDepth, UnitPreferences(all: sheet.depthUnits))),
      Figure.row("Last dive", sheet.lastDiveStart.map { DateText.diveDate($0, relativeTo: today) }),
    ].compactMap { $0 }
    insurance = details.insurancePolicies.map { policy in
      [
        Figure.row("Provider", policy.provider),
        Figure.row("Policy number", policy.number),
        Figure.row("Expires", policy.expiresOn.map { DateText.date($0, relativeTo: today) }),
      ].compactMap { $0 }
    }.filter { !$0.isEmpty }
    emergencyContacts = details.emergencyContacts.map { contact in
      [
        Figure.row("Name", contact.name),
        Figure.row("Phone", contact.phone),
        Figure.row("Relationship", contact.relationship),
      ].compactMap { $0 }
    }.filter { !$0.isEmpty }
    cards = sheet.cards.map { CheckinCardContent($0, today: today) }
  }
}

extension Fact {
  /// A detail with a value, or nil to leave it out, as `Figure.row` does.
  fileprivate static func detail(_ label: String, _ value: String?, icon: Icon) -> Fact? {
    guard let value, !value.isEmpty else { return nil }
    return Fact(text: value, icon: icon, accessibilityLabel: label)
  }
}
