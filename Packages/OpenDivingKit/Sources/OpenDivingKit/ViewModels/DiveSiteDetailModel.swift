import Foundation
import Observation

/// One dive site as the sites map's panel shows it: the site, every dive there a page at a time,
/// and the species seen on them with their photos.
///
/// A site the phone has opened before shows at once from the account's cache, its dives and
/// species with it, while it is fetched behind; a fetch that fails leaves it standing, under
/// ``lastUpdated``. With no route nothing is asked for, and ``followRoute()`` reads again once one
/// appears. A 404 for the site means the server no longer has it, and the phone forgets it.
@MainActor
@Observable
public final class DiveSiteDetailModel: AccountStoresObserver, ReloadingListObserver {
  public let siteUUID: UUID
  public private(set) var phase: DetailPhase<DiveSiteRead> = .loading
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
  private var fetchedAt: Date?
  /// When this visit's read behind the copy on screen landed.
  private var readAt: Date?
  public let dives: PagedList<DiveListItem>
  public private(set) var species: SpeciesSeen = .none
  public let photos: SpeciesCardPhotos
  /// A Commons record's history where the server edits the Commons: empty until this visit's
  /// read lands, and empty when it fails. Kept in no cache, so a name taken off, renamed or
  /// deleted is gone on the next open.
  public private(set) var history: [DiveSiteHistoryEntryRead] = []

  /// The queue holds an edit of this site, which the panel shows once it lands.
  public private(set) var hasPendingEdit = false
  /// The *Withdraw* on the panel's proposal notice.
  public let withdrawal: ProposalWithdrawal
  /// The *Replace with Commons site* on the panel's match notice.
  public let replacement: CommonsSiteReplacement

  @ObservationIgnored private let session: Session
  /// The last read of the site was skipped for want of a route.
  @ObservationIgnored private var skippedForRoute = false
  /// The panel went away before its species and history were read.
  @ObservationIgnored private var cutShort = false
  /// The read a queued edit landing started.
  @ObservationIgnored var reloading: Task<Void, Never>?

  public init(session: Session, siteUUID: UUID) {
    self.session = session
    self.siteUUID = siteUUID
    photos = SpeciesCardPhotos(session: session)
    withdrawal = ProposalWithdrawal(session: session)
    replacement = CommonsSiteReplacement(session: session)
    dives = PagedList(
      session: session, itemsPerPage: APIClient.nestedListPageSize, cache: .siteDives(siteUUID),
      routed: true
    ) { client, page, itemsPerPage in
      try await client.dives(page: page, itemsPerPage: itemsPerPage, diveSiteUUID: siteUUID)
    }
  }

  /// The site, then its dives, its species and its history; on a return, what leaving the panel
  /// left unread.
  public func load() async {
    if phase.isLoaded { return await reread() }
    showCached()
    await readSite()
    guard case .loaded(let site) = phase else { return }
    async let list: Void = dives.rereadIfStale()
    await readBeside(site)
    await list
  }

  /// The species again, after a read of them failed.
  public func retrySpecies() async {
    if case .loaded(let site) = phase { await readSpecies(site) }
  }

  /// What the panel shows of the site beside its dives.
  private func readBeside(_ site: DiveSiteRead) async {
    async let seen: Void = readSpecies(site)
    async let changes: Void = readHistory(site)
    _ = await (seen, changes)
    cutShort = Task.isCancelled
  }

  /// Takes back the diver's proposal on the site and reads the site again.
  public func withdraw(_ proposal: UUID) async {
    await withdrawal.withdraw(proposal) { await reloadWithEveryList(on: session) }
  }

  /// Replaces the site with the Commons record, answering the record the panel gives way to; nil
  /// with the reason on ``replacement``.
  public func replace(with record: UUID) async -> DiveSiteRead? {
    await replacement.replace(siteUUID, with: record) { await reloadWithEveryList(on: session) }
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
    if stale { await readSite() }
    guard case .loaded(let site) = phase else { return }
    async let list: Void = dives.rereadIfStale()
    if stale || cutShort {
      await readBeside(site)
    } else if species.isFailed {
      await readSpecies(site)
    }
    await list
  }

  private func showCached() {
    guard let stores = AccountStores.current(session), let entry = stores.cache.site(siteUUID)
    else { return }
    if stores.loaded { stores.cache.touchSite(siteUUID) }
    fetchedAt = entry.fetchedAt
    copyOutlivedRead = false
    phase = .loaded(entry.value.site)
    if entry.value.site.speciesCount > 0 {
      species = entry.value.species.map(SpeciesSeen.loaded) ?? .loading
    }
    dives.showKept()
    watchStores()
  }

  private func readSite() async {
    defer { copyOutlivedRead = true }
    let wasLoaded = phase.isLoaded
    if !wasLoaded { phase = .loading }
    let stores = AccountStores.current(session)
    do {
      let site = try await session.routedClient().diveSite(siteUUID)
      skippedForRoute = false
      fetchedAt = nil
      readAt = Date()
      phase = .loaded(site)
      keep(site, fetchedUnder: stores)
      watchStores()
    } catch {
      skippedForRoute = APIError(error) == .noRoute
      let next = DetailPhase<DiveSiteRead>.failure(error)
      if !wasLoaded || next == .notFound { phase = next }
      if next == .notFound {
        fetchedAt = nil
        readAt = nil
        // After the phase, so the lists' signal does not send this panel reading again.
        storesForAnswer(fetchedUnder: stores, session: session)?.forgetSite(siteUUID)
      }
    }
  }

  /// Writes `site` with the species on screen, or those kept while they have not loaded.
  private func keep(_ site: DiveSiteRead, fetchedUnder stores: AccountStores?) {
    guard let cache = cacheForAnswer(fetchedUnder: stores, session: session) else { return }
    let entries: [SpeciesLifeListEntry]? =
      if case .loaded(let entries) = species { entries } else {
        cache.site(siteUUID)?.value.species
      }
    cache.writeSite(AccountCache.Site(site: site, species: entries), fetchedAt: Date())
  }

  private func watchStores() {
    guard let stores = AccountStores.current(session) else { return }
    let hub = OutboxHub.hub(for: stores.directory)
    hub.observe(self)
    hub.observeLists(self)
    accountStoresChanged()
  }

  func accountStoresChanged() {
    let ref = RecordRef.server(siteUUID)
    hasPendingEdit =
      AccountStores.current(session)?.outbox.items().contains { item in
        if case .updateDiveSite(ref, _) = item.operation { !item.isFailed } else { false }
      } ?? false
  }

  /// A write landed, perhaps this site's edit or a sighting on one of its dives: the panel reads
  /// the site and its species again. Its dives are a list, which reads itself.
  func accountListsChanged() {
    guard phase.isLoaded else { return }
    reloading = Task {
      await readSite()
      if case .loaded(let site) = phase { await readSpecies(site) }
    }
  }

  /// Read whole, as the web reads it, once the server has said it edits the Commons.
  private func readHistory(_ site: DiveSiteRead) async {
    guard site.isCommons else { return }
    await session.loadServerInfo()
    guard session.isCommonsPrimary else { return }
    let siteUUID = siteUUID
    do {
      let client = try session.routedClient()
      history = try await APIClient.allPages { page, itemsPerPage in
        try await client.diveSiteHistory(siteUUID, page: page, itemsPerPage: itemsPerPage)
      }
    } catch {
      history = []
    }
  }

  /// Read whole, as the web reads it: a site's species are a list worth seeing entire.
  private func readSpecies(_ site: DiveSiteRead) async {
    guard site.speciesCount > 0 else {
      species = .none
      return
    }
    if case .loaded = species {} else { species = .loading }
    let siteUUID = siteUUID
    let stores = AccountStores.current(session)
    do {
      let client = try session.routedClient()
      let entries = try await APIClient.allPages { page, itemsPerPage in
        try await client.speciesLifeList(
          diveSiteUUID: siteUUID, page: page, itemsPerPage: itemsPerPage)
      }
      species = .loaded(entries)
      if case .loaded(let shown) = phase, fetchedAt == nil {
        keep(shown, fetchedUnder: stores)
      }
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
