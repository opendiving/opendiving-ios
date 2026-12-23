import Foundation
import Observation

/// One trip's page: the trip, its own dives a page at a time, the contacts its *Info* tab
/// names — each part's accommodation and the trip's dive centres — and the species seen on its
/// dives with their photos.
///
/// A trip the phone has opened before shows at once from the account's cache, its dives,
/// contacts and species with it, while it is fetched behind; a fetch that fails leaves it
/// standing, under ``lastUpdated``. With no route nothing is asked for, and ``followRoute()``
/// reads again once one appears. A 404 for the trip means the server no longer has it, and the
/// phone forgets it.
@MainActor
@Observable
public final class TripDetailModel: AccountStoresObserver, AccountListsObserver {
  public let tripUUID: UUID
  public private(set) var phase: DetailPhase<TripRead> = .loading
  /// When the phone's copy on screen was fetched: while the phone has no route, and once a read
  /// has ended and left a kept copy there — failed, refused for want of a route, or cut short —
  /// until one lands in its place. Nil while a read behind the copy is on its way with a route,
  /// so one that lands never flashes the line saying how old the copy is.
  public var lastUpdated: Date? {
    if copyOutlivedRead, let fetchedAt { return fetchedAt }
    guard session.isWithoutRoute, phase.isLoaded else { return nil }
    return fetchedAt ?? readAt
  }
  /// A read has ended since the copy on screen was shown, without taking its place.
  private var copyOutlivedRead = false
  /// When the cache's copy on screen was fetched; nil once this visit's read has landed.
  private(set) var fetchedAt: Date?
  /// When this visit's read behind the copy on screen landed.
  private var readAt: Date?
  /// The contacts read so far, by uuid. One that failed to read is left out, and the card
  /// draws the part or the line without it.
  public private(set) var contacts: [UUID: ContactRead] = [:]
  /// The trip's own dives, newest first. Candidates — dives on no trip whose day a part
  /// covers — are not among them.
  public let dives: PagedList<DiveListItem>
  public private(set) var species: SpeciesSeen = .none
  public let photos: SpeciesCardPhotos

  /// The queue holds an edit of this trip, which the page shows once it lands.
  public private(set) var hasPendingEdit = false

  @ObservationIgnored private let session: Session
  /// The last read of the trip was skipped for want of a route.
  @ObservationIgnored private var skippedForRoute = false
  /// The page went away before its contacts and species were read.
  @ObservationIgnored private var cutShort = false
  /// The read a queued edit landing started.
  @ObservationIgnored var reloading: Task<Void, Never>?

  public init(session: Session, tripUUID: UUID) {
    self.session = session
    self.tripUUID = tripUUID
    photos = SpeciesCardPhotos(session: session)
    dives = PagedList(
      session: session, itemsPerPage: APIClient.nestedListPageSize, cache: .tripDives(tripUUID),
      routed: true
    ) { client, page, itemsPerPage in
      try await client.dives(page: page, itemsPerPage: itemsPerPage, tripUUID: tripUUID)
    }
  }

  /// The trip, then its dives, its contacts and its species; on a return, what leaving the page
  /// left unread.
  public func load() async {
    if phase.isLoaded { return await reread() }
    showCached()
    await readTrip()
    guard case .loaded(let trip) = phase else { return }
    async let list: Void = dives.rereadIfStale()
    await readBeside(trip)
    await list
  }

  /// Pull-to-refresh: the trip, its dives from the first page, its contacts and its species
  /// again. A trip already on screen stays there when the refresh fails.
  public func refresh() async {
    await readTrip()
    guard case .loaded(let trip) = phase else { return }
    async let list: Void = dives.refresh()
    await readBeside(trip)
    await list
  }

  /// What the page shows of the trip beside its dives.
  private func readBeside(_ trip: TripRead) async {
    async let names: Void = readContacts(trip)
    async let seen: Void = readSpecies(trip)
    _ = await (names, seen)
    cutShort = Task.isCancelled
  }

  /// Reads again what a route can mend — now, if a read was skipped for want of one that has
  /// since appeared, and each time one appears — until the calling task is cancelled.
  public func followRoute() async {
    if skippedForRoute, session.connectivity.isRouteAvailable { await reread() }
    await session.connectivity.eachRouteAppearance { await reread() }
  }

  func reread() async {
    let stale =
      switch phase {
      case .loaded: fetchedAt != nil
      case .failed: true
      case .loading, .notFound: false
      }
    if stale { await readTrip() }
    guard case .loaded(let trip) = phase else { return }
    async let list: Void = dives.rereadIfStale()
    if stale || cutShort {
      await readBeside(trip)
    } else if species.isFailed {
      await readSpecies(trip)
    }
    await list
  }

  private func showCached() {
    guard let stores = AccountStores.current(session), let entry = stores.cache.trip(tripUUID)
    else { return }
    if stores.loaded { stores.cache.touchTrip(tripUUID) }
    fetchedAt = entry.fetchedAt
    copyOutlivedRead = false
    phase = .loaded(entry.value.trip)
    contacts = Dictionary(entry.value.contacts.map { ($0.uuid, $0) }) { _, last in last }
    if entry.value.trip.speciesCount > 0 {
      species = entry.value.species.map(SpeciesSeen.loaded) ?? .loading
    }
    dives.showKept()
    watchStores()
  }

  private func readTrip() async {
    defer { copyOutlivedRead = true }
    let wasLoaded = phase.isLoaded
    if !wasLoaded { phase = .loading }
    let stores = AccountStores.current(session)
    do {
      let trip = try await session.routedClient().trip(tripUUID)
      skippedForRoute = false
      fetchedAt = nil
      readAt = Date()
      phase = .loaded(trip)
      keep(trip, fetchedUnder: stores)
      watchStores()
    } catch {
      skippedForRoute = APIError(error) == .noRoute
      let next = DetailPhase<TripRead>.failure(error)
      if !wasLoaded || next == .notFound { phase = next }
      if next == .notFound {
        fetchedAt = nil
        readAt = nil
        // After the phase, so the lists' signal does not send this page reading again.
        storesForAnswer(fetchedUnder: stores, session: session)?.forgetTrip(tripUUID)
      }
    }
  }

  /// Writes `trip` with the contacts it names that have been read, and the species on screen or
  /// those kept while they have not loaded.
  private func keep(_ trip: TripRead, fetchedUnder stores: AccountStores?) {
    guard let cache = cacheForAnswer(fetchedUnder: stores, session: session) else { return }
    let named = TripSummary.contactUUIDs(trip).compactMap { contacts[$0] }
    let entries: [SpeciesLifeListEntry]? =
      if case .loaded(let entries) = species { entries } else {
        cache.trip(tripUUID)?.value.species
      }
    cache.writeTrip(
      AccountCache.Trip(trip: trip, contacts: named, species: entries), fetchedAt: Date())
  }

  private func watchStores() {
    guard let stores = AccountStores.current(session) else { return }
    let hub = OutboxHub.hub(for: stores.directory)
    hub.observe(self)
    hub.observeLists(self)
    accountStoresChanged()
  }

  func accountStoresChanged() {
    let ref = RecordRef.server(tripUUID)
    hasPendingEdit =
      AccountStores.current(session)?.outbox.items().contains { item in
        if case .updateTrip(ref, _) = item.operation { !item.isFailed } else { false }
      } ?? false
  }

  /// A write landed, perhaps this trip's edit or a sighting on one of its dives: the page reads
  /// the trip and its species again. Its dives are a list, which reads itself.
  func accountListsChanged() {
    guard phase.isLoaded else { return }
    reloading = Task {
      await readTrip()
      if case .loaded(let trip) = phase { await readBeside(trip) }
    }
  }

  private func readContacts(_ trip: TripRead) async {
    guard let client = try? session.routedClient() else { return }
    let stores = AccountStores.current(session)
    let uuids = TripSummary.contactUUIDs(trip)
    let read = await withTaskGroup(of: ContactRead?.self) { group in
      for uuid in uuids {
        group.addTask { try? await client.contact(uuid) }
      }
      var read: [UUID: ContactRead] = [:]
      for await contact in group {
        if let contact { read[contact.uuid] = contact }
      }
      return read
    }
    // Merged, so a refresh that cannot reach one keeps the name already shown.
    contacts.merge(read) { _, new in new }
    if case .loaded(let shown) = phase, fetchedAt == nil { keep(shown, fetchedUnder: stores) }
  }

  /// Read whole, as the site's are: a trip's species are a list worth seeing entire.
  private func readSpecies(_ trip: TripRead) async {
    guard trip.speciesCount > 0 else {
      species = .none
      return
    }
    if case .loaded = species {} else { species = .loading }
    let tripUUID = tripUUID
    let stores = AccountStores.current(session)
    do {
      let client = try session.routedClient()
      let entries = try await APIClient.allPages { page, itemsPerPage in
        try await client.tripSpecies(tripUUID, page: page, itemsPerPage: itemsPerPage)
      }
      species = .loaded(entries)
      if case .loaded(let shown) = phase, fetchedAt == nil { keep(shown, fetchedUnder: stores) }
    } catch {
      if case .loaded = species { return }
      // Still loading, so the next return has to ask again.
      guard !Task.isCancelled else {
        cutShort = true
        return
      }
      species = .failed(APIError(error))
    }
  }
}
