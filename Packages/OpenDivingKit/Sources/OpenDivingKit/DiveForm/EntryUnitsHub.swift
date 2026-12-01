import Foundation
import Observation

/// One account's ``EntryUnits`` as the process holds them, so every form open over the account
/// reads the same: a toggle flipped in a record sheet shows in the dive form under it, and units
/// saved from the units sheet show in every form at once. A form's model takes it as it opens,
/// which reads the file again — a forget removes the file, and the overrides with it.
@MainActor
@Observable
final class EntryUnitsHub {
  private static var hubs: [String: EntryUnitsHub] = [:]

  private(set) var entry: EntryUnits
  /// Units the account took from the units sheet that the session could not read back, and how
  /// many times it had read the account then.
  private var taken: (units: UnitPreferences, reads: Int)?
  @ObservationIgnored private let store: EntryUnitsStore?

  private init(store: EntryUnitsStore?) {
    self.store = store
    entry = store?.load() ?? EntryUnits()
  }

  /// The hub over `store`, holding what its file holds now; with no store, a form's own.
  static func hub(for store: EntryUnitsStore?) -> EntryUnitsHub {
    guard let store else { return EntryUnitsHub(store: nil) }
    let key = store.file.standardizedFileURL.path
    guard let hub = hubs[key] else {
      let hub = EntryUnitsHub(store: store)
      hubs[key] = hub
      return hub
    }
    let stored = store.load()
    if hub.entry != stored { hub.entry = stored }
    return hub
  }

  /// The hub of the account whose stores the session names.
  static func current(_ session: Session) -> EntryUnitsHub {
    hub(
      for: AccountStores.current(session).map {
        EntryUnitsStore(store: $0.store, origin: $0.origin, account: $0.account)
      })
  }

  /// The account's units as every form reads them: units it took that the session has not read
  /// back, then the account as the session holds it, then `opened`, as the form found them.
  func account(_ session: Session, opened: UnitPreferences) -> UnitPreferences {
    if let taken, taken.reads == session.accountReads { return taken.units }
    return session.user?.unitPreferences ?? opened
  }

  /// The account took `units` and the session could not read them back: the forms type in them
  /// until the session reads the account again.
  func take(_ units: UnitPreferences, session: Session) {
    taken = (units, session.accountReads)
  }

  /// Flips `measure` and keeps the choice; one that cannot be written lasts until a form opens
  /// over the account again.
  func toggle(_ measure: Measure, account: UnitPreferences) {
    entry.toggle(measure, account: account)
    try? store?.save(entry)
  }

  /// Drops every override, so each dimension is typed in the account's units.
  func clear() {
    entry = EntryUnits()
    try? store?.save(entry)
  }
}
