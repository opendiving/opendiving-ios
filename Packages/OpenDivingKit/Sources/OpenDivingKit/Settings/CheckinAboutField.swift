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

  /// What the row shows of `draft`: the detail as it will be saved, or nil while it is blank.
  public func shown(in draft: CheckinDetailsDraft) -> String? {
    let text: String
    switch self {
    case .dateOfBirth:
      guard let day = draft.dateOfBirth else { return nil }
      // A birthday is never *Yesterday*.
      text = DateText.date(day, relativeTo: nil)
    case .phone: text = draft.phone
    case .email: text = draft.email
    }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}
