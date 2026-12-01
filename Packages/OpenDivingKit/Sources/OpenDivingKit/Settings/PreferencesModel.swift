import Observation

/// *Preferences*: the account's units, saved on change, and its tags.
@MainActor
@Observable
public final class PreferencesModel {
  public let write: AccountWrite
  public let tags: TagsModel
  @ObservationIgnored private let session: Session

  public init(session: Session) {
    self.session = session
    write = AccountWrite(session: session)
    tags = TagsModel(session: session)
  }

  /// The units as the account has them, with what the diver just chose laid over them.
  public var units: UnitPreferences {
    session.units.merging(write.shown?.unitPreferences ?? [:])
  }

  /// A quick choice: every family in `system`, sent as all five.
  public func setUnits(_ system: UnitSystem) async {
    let all = UnitPreferences(all: system)
    guard all != units else { return }
    await write.save(
      UserUpdate(
        unitPreferences: Dictionary(
          uniqueKeysWithValues: UnitFamily.allCases.map {
            ($0, system)
          })))
  }

  /// One family's choice, sent alone so the others keep what the account holds.
  public func setUnit(_ family: UnitFamily, to system: UnitSystem) async {
    guard units[family] != system else { return }
    await write.save(UserUpdate(unitPreferences: [family: system]))
  }
}
