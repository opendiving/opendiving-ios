import Observation

/// The units sheet a long press on a unit toggle opens: the account's units, offered as
/// *Preferences* offers them and kept here until *Save*, which sends them and drops every toggle
/// this phone keeps — so each box on every form open is typed in the units saved.
@MainActor
@Observable
public final class UnitPreferencesModel {
  /// The units chosen, the account's until the diver picks others.
  public var units: UnitPreferences
  public let write: AccountWrite
  @ObservationIgnored private let session: Session
  @ObservationIgnored private let hub: EntryUnitsHub
  @ObservationIgnored private let openedAccount: UnitPreferences

  public init(session: Session) {
    self.session = session
    write = AccountWrite(session: session)
    let hub = EntryUnitsHub.current(session)
    let opened =
      AccountFormSettings.current(session, account: AccountStores.current(session)?.account)?
      .units ?? .metric
    self.hub = hub
    openedAccount = opened
    units = hub.account(session, opened: opened)
  }

  /// The account's units as the forms read them.
  public var account: UnitPreferences { hub.account(session, opened: openedAccount) }

  /// A quick choice: every family in `system`.
  public func chooseAll(_ system: UnitSystem) {
    units = UnitPreferences(all: system)
  }

  /// Whether *Save* changes anything: a family of the account's, or a box this phone types in
  /// another system than its family's.
  public var hasChanges: Bool {
    units != account
      || Measure.entryDimensions.contains {
        hub.entry.units($0, account: units) != units.system(for: $0)
      }
  }

  /// Sends the families that differ from the account's, then drops the toggles. False when the
  /// account's write saved nothing, with ``AccountWrite/failure`` saying why, and the toggles
  /// stay.
  public func save() async -> Bool {
    let changed = Dictionary(
      uniqueKeysWithValues: UnitFamily.allCases.filter { units[$0] != account[$0] }.map {
        ($0, units[$0])
      })
    if !changed.isEmpty {
      guard await write.save(UserUpdate(unitPreferences: changed)) else { return false }
      if let taken = write.shown?.unitPreferences {
        hub.take(account.merging(taken), session: session)
      }
    }
    hub.clear()
    return true
  }
}
