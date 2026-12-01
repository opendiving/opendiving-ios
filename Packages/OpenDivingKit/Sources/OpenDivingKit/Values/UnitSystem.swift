/// One measurement family's system, as each member of `UserRead.unitPreferences` names it on the
/// wire.
public enum UnitSystem: String, Sendable, Hashable, CaseIterable, Codable {
  case metric
  case imperial
}
