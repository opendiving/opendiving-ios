/// The measurement families an account chooses a system for, one by one, as
/// `UserRead.unitPreferences` names them. Every ``Measure`` belongs to one of them.
public enum UnitFamily: String, Sendable, Hashable, CaseIterable, Codable, CodingKey,
  CodingKeyRepresentable
{
  case depth
  case pressure
  case volume
  case weight
  case temperature
}
