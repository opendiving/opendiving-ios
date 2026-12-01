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
