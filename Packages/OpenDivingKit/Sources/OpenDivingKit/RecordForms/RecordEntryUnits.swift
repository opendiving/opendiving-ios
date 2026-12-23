import Foundation
import Observation

/// The units a record sheet's measured boxes take — the account's, or the diver's override on
/// this phone, which every form open shares — and the toggle beside each.
@MainActor
@Observable
public final class RecordEntryUnits {
  @ObservationIgnored private let session: Session
  @ObservationIgnored private let hub: EntryUnitsHub
  @ObservationIgnored private let openedAccount: UnitPreferences

  public init(session: Session) {
    self.session = session
    hub = .current(session)
    openedAccount =
      AccountFormSettings.current(session, account: AccountStores.current(session)?.account)?
      .units ?? .metric
  }

  public var entry: EntryUnits { hub.entry }

  /// The account's units, read live, so a change saved while the sheet is open reaches it.
  public var account: UnitPreferences { hub.account(session, opened: openedAccount) }

  public func units(_ measure: Measure) -> UnitSystem {
    entry.units(measure, account: account)
  }

  /// Flips `measure` and keeps the choice.
  public func toggle(_ measure: Measure) {
    hub.toggle(measure, account: account)
  }
}
