import Foundation

/// *About You*'s details, each a row of the check-in form that opens a screen of its own, as
/// *Account*'s name does.
public enum CheckinAboutField: CaseIterable, Hashable, Sendable {
  case dateOfBirth, phone, email

  public var label: String {
    switch self {
    case .dateOfBirth: "Date of birth"
    case .phone: "Phone number"
    case .email: "Email"
    }
  }

  /// The check-in page's own symbol for the detail.
  public var icon: Icon {
    switch self {
    case .dateOfBirth: .cake
    case .phone: .phone
    case .email: .mail
    }
  }

  /// The box a refusal names.
  public var field: CheckinField {
    switch self {
    case .dateOfBirth: .dateOfBirth
    case .phone: .phone
    case .email: .email
    }
  }

  /// The draft's text a text field edits; nil for the date of birth, which a date picker edits.
  public var text: WritableKeyPath<CheckinDetailsDraft, String>? {
    switch self {
    case .dateOfBirth: nil
    case .phone: \.phone
    case .email: \.email
    }
  }

  /// What the row shows of `draft`: the detail as it will be saved, or nil while it is blank.
  public func shown(in draft: CheckinDetailsDraft) -> String? {
    guard let text else { return draft.dateOfBirth.map(Self.birthday) }
    return CheckinDetailsDraft.orNil(draft[keyPath: text])
  }

  /// A date of birth as the form and the sheet show it: a birthday is never *Yesterday*.
  public static func birthday(_ day: CalendarDate) -> String {
    DateText.date(day, relativeTo: nil)
  }
}
