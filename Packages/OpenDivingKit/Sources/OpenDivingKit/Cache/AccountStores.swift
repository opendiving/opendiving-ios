import Foundation

/// Whose stores the session names, and what may be done with them.
///
/// Signed in they are the session's own account's — `Session.user`, never the last-account
/// pointer, which names whoever loaded last and so, after a sign-in, may be somebody else.
/// Once the account has loaded in this process nothing holds them back. Before then they are
/// the account as this session last read it, which a cold start remembers: read and written
/// to, every write marked as made before the account was known, nothing sent and no cache
/// written. A session that has not read its account yet — a sign-in's answer names none — has
/// none, so nothing the phone keeps for another account is shown under its token. Signed out
/// they are the pointer's account's, unmarked. With no pointer, there are none.
struct AccountStores: Sendable {
  let store: ServerStateStore
  let origin: ServerOrigin
  let account: UUID
  /// Signed in, account not yet loaded: what is written now is marked.
  let marked: Bool
  /// Signed in with the account loaded: the flush runs and the caches are written.
  let loaded: Bool

  @MainActor
  static func current(_ session: Session) -> AccountStores? {
    guard let origin = session.state.origin else { return nil }
    if case .signedIn = session.state {
      guard let user = session.user else { return nil }
      let loaded = session.accountLoaded
      return AccountStores(
        store: session.store, origin: origin, account: user.uuid, marked: !loaded,
        loaded: loaded)
    }
    guard let last = session.store.lastAccount(for: origin) else { return nil }
    return AccountStores(
      store: session.store, origin: origin, account: last, marked: false, loaded: false)
  }

  var directory: URL { store.directory(for: origin, account: account) }
  var outbox: OutboxStore { OutboxStore(store: store, origin: origin, account: account) }
  var inbox: InboxStore { InboxStore(store: store, origin: origin, account: account) }
  var cache: AccountCache { AccountCache(store: store, origin: origin, account: account) }
  var checkinSheet: CheckinSheetStore {
    CheckinSheetStore(store: store, origin: origin, account: account)
  }
  var downloads: DownloadStore { DownloadStore(store: store, origin: origin, account: account) }
  var computers: DiveComputerStore {
    DiveComputerStore(store: store, origin: origin, account: account)
  }
  /// The cache, when it may be written.
  var writableCache: AccountCache? { loaded ? cache : nil }

  /// The records no list or picker offers: those the server said are gone, and those whose delete
  /// waits to be sent.
  @MainActor
  var goneRecords: Set<UUID> {
    Set(OutboxHub.hub(for: directory).deleted.keys).union(
      outbox.items().filter { !$0.isFailed }.compactMap(\.operation.deletedRecord))
  }

  /// The server answered 404 for the dive, so it no longer has it: the cache and every list on
  /// screen drop it.
  @MainActor
  func forgetDive(_ uuid: UUID) {
    cache.removeDive(uuid)
    leaveLists([uuid])
  }

  /// As ``forgetDive(_:)``, for a dive site.
  @MainActor
  func forgetSite(_ uuid: UUID) {
    cache.removeSite(uuid)
    leaveLists([uuid])
  }

  /// As ``forgetDive(_:)``, for a trip.
  @MainActor
  func forgetTrip(_ uuid: UUID) {
    cache.removeTrip(uuid)
    leaveLists([uuid])
  }

  /// A merge absorbed dives into the one that survived: the cache and every list on screen drop
  /// each absorbed dive, and a copy the phone keeps of the survivor becomes the merge's.
  @MainActor
  func forgetMerged(_ result: DiveMergeResult) {
    let cache = cache
    for uuid in result.removedDiveUuids { cache.removeDive(uuid) }
    if var kept = cache.dive(result.dive.uuid)?.value {
      kept.replace(result.dive)
      cache.writeDive(kept)
    }
    leaveLists(result.removedDiveUuids)
  }

  /// As ``forgetDive(_:)``, for one of More's records, with its page's lists.
  @MainActor
  func forgetRecord<Record>(_ kind: KeptRecordKind<Record>, _ uuid: UUID) {
    cache.removeRecord(kind, uuid)
    leaveLists([uuid])
  }

  /// Every list on screen leaves these rows out at once, as after a landed delete, and fetches
  /// again for what their going changed.
  @MainActor
  private func leaveLists(_ uuids: [UUID]) {
    let hub = OutboxHub.hub(for: directory)
    for uuid in uuids { hub.gone(uuid) }
    hub.changed()
    hub.listsChanged()
  }

  func sameAccount(_ other: AccountStores?) -> Bool {
    other?.origin == origin && other?.account == account && other?.loaded == loaded
  }
}

/// Whether an answer fetched while the session stood at `before` may be written to the cache
/// of the account the session names now: only once the account has loaded, and only when the
/// fetch either began before any account was known — the token was the loaded account's — or
/// under that same account, loaded or as last read, since signed in the stores before the load
/// are the token's own account's.
@MainActor
func cacheForAnswer(fetchedUnder before: AccountStores?, session: Session) -> AccountCache? {
  storesForAnswer(fetchedUnder: before, session: session)?.cache
}

/// The stores ``cacheForAnswer(fetchedUnder:session:)`` writes to, under the same conditions.
@MainActor
func storesForAnswer(fetchedUnder before: AccountStores?, session: Session) -> AccountStores? {
  guard let now = AccountStores.current(session), now.loaded else { return nil }
  if let before, before.origin != now.origin || before.account != now.account { return nil }
  return now
}
