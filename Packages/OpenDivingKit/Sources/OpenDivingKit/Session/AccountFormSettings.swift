import Foundation

/// The two values of an account the dive form reads, kept in the account's directory when the
/// account loads so that a signed-out form still writes in the diver's units and hides what
/// the diver hid. The rest of the account goes at sign-out.
public struct AccountFormSettings: Codable, Hashable, Sendable {
  public let units: UnitPreferences
  /// `UserRead.diveFormHiddenFields`, as last read.
  public let diveFormHiddenFields: [String]

  public init(units: UnitPreferences, diveFormHiddenFields: [String]) {
    self.units = units
    self.diveFormHiddenFields = diveFormHiddenFields
  }

  enum CodingKeys: String, CodingKey {
    case unitPreferences, diveFormHiddenFields
    /// What a build holding one system for the whole account wrote, read as every family in it
    /// so a form opened signed out before the next account load still writes in those units.
    case units
  }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    if let units = try c.decodeIfPresent(UnitPreferences.self, forKey: .unitPreferences) {
      self.units = units
    } else {
      let system = try c.decodeIfPresent(String.self, forKey: .units)
      self.units = UnitPreferences(all: system.flatMap(UnitSystem.init(rawValue:)) ?? .metric)
    }
    diveFormHiddenFields = try c.decode([String].self, forKey: .diveFormHiddenFields)
  }

  public func encode(to encoder: any Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(units, forKey: .unitPreferences)
    try c.encode(diveFormHiddenFields, forKey: .diveFormHiddenFields)
  }
}

extension AccountFormSettings {
  /// What a form honours: the account's as `GET /user` read them, or as the phone kept them when
  /// it last could — signed out, or before the account loads.
  @MainActor
  static func current(_ session: Session, account: UUID?) -> AccountFormSettings? {
    if let user = session.user {
      return AccountFormSettings(
        units: user.unitPreferences, diveFormHiddenFields: user.diveFormHiddenFields)
    }
    guard let origin = session.state.origin, let account else { return nil }
    return session.store.formSettings(for: origin, account: account)
  }
}
