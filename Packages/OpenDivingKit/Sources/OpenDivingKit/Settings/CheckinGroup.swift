/// The three groups of the check-in details. A save sends the groups the diver changed and no
/// other, so a stale copy of the form cannot revert a group it did not touch.
public enum CheckinGroup: String, CaseIterable, Hashable, Sendable, Identifiable {
  case about
  case insurance
  case emergency

  public var id: Self { self }

  public var title: String {
    switch self {
    case .about: "About You"
    case .insurance: "Dive Insurance"
    case .emergency: "Emergency Contacts"
    }
  }
}
