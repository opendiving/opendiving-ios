import Foundation
import Observation

/// One dive's page as it loads: the dive, then what it names — its trip, its course, its
/// dive centre, the dives either side and the dives a merge is offered over — each of which may
/// fail without failing the page, as the web hides a link it could not resolve.
///
/// A dive the phone has opened before shows at once from the account's cache while it is
/// fetched behind; a fetch that fails leaves it standing, under ``lastUpdated``. While
/// the queue holds an edit of the dive that has not failed, the edit's values are laid over it
/// and ``hasPendingEdit`` says so, until the flush reads the dive back. A 404 for the dive —
/// to the fetch or to a queued edit — means the server no longer has it: the page fails with
/// the API's sentence in place of any cached copy, and the phone forgets the dive. With no route
/// nothing is asked for, and ``followRoute()`` reads again once one appears.
@MainActor
@Observable
public final class DiveDetailModel: AccountStoresObserver {
  public enum Phase: Equatable, Sendable {
    case loading
    case loaded(DiveReadWithMixtures)
    case failed(APIError)
  }

  /// The dive asked for: the one on screen, or the one the pager is stepping to. What is on
  /// screen is the loaded dive's own uuid.
  public private(set) var diveUUID: UUID
  public private(set) var phase: Phase = .loading
  public private(set) var trip: TripRead?
  public private(set) var course: CourseRead?
  public private(set) var contact: ContactRead?
  public private(set) var neighbors: DiveNeighbors?
  /// The server's run of dives around this one, for a dive with a recording: the merge sheet's
  /// rows, and whether the page suggests merging. Nil offline, as the merge needs the server.
  public private(set) var mergeCandidates: DiveMergeCandidates?
  /// *Keep them separate* is on its way.
  public private(set) var isKeepingSeparate = false
  /// Why the last *Keep them separate* changed nothing.
  public private(set) var keepSeparateError: String?
  /// What the page just did — merged dives, or kept them separate — until the page next loads.
  public private(set) var notice: String?
  /// A step of the pager is on its way; the dive being left stays on screen until it lands.
  public private(set) var isStepping = false
  /// When the phone's copy on screen was fetched: while the phone has no route, and once a read
  /// has ended and left a kept copy there — failed, refused for want of a route, or cut short —
  /// until one lands in its place. Nil while a read behind the copy is on its way with a route,
  /// so one that lands never flashes the line saying how old the copy is.
  public var lastUpdated: Date? {
    if copyOutlivedRead, let fetchedAt { return fetchedAt }
    guard session.isWithoutRoute, case .loaded = phase else { return nil }
    return fetchedAt ?? baseAt
  }
  /// A read has ended since the copy on screen was shown, without taking its place.
  private var copyOutlivedRead = false
  /// When the dive shown was fetched, while it is the cache's rather than this visit's.
  public private(set) var fetchedAt: Date?
  /// Why the fetch behind a cached dive failed; the cached dive stays on screen.
  public private(set) var refreshError: APIError?
  /// The queue holds an edit of this dive, which the dive shown already carries.
  public private(set) var hasPendingEdit = false

  @ObservationIgnored private let session: Session
  @ObservationIgnored private var generation = 0
  /// The last read of the dive was skipped for want of a route.
  @ObservationIgnored private var skippedForRoute = false
  /// The page went away before the dive, or what it names, was read.
  @ObservationIgnored private var cutShort = false
  /// The dive as the server or the cache gave it, before any queued edit.
  @ObservationIgnored private var base: DiveReadWithMixtures?
  /// When the server answered `base`, so a newer copy in the cache replaces it.
  @ObservationIgnored private var baseAt = Date.distantPast

  public init(session: Session, diveUUID: UUID) {
    self.session = session
    self.diveUUID = diveUUID
  }

  /// The dive on screen, queued edits included: what the edit form starts from.
  public var dive: DiveReadWithMixtures? {
    if case .loaded(let dive) = phase { dive } else { nil }
  }

  /// The page's content in the account's units, once the dive has loaded.
  public var content: DiveDetailContent? {
    guard case .loaded(let dive) = phase else { return nil }
    return DiveDetailContent(
      dive: dive, trip: trip, course: course, contact: contact, people: session.people,
      units: session.units)
  }

  /// Loads the dive this model was opened on, or retries it.
  public func load() async {
    await load(diveUUID)
  }

  /// The page on screen again: what leaving it left unread is read now.
  public func returned() async {
    if cutShort { await reload(diveUUID, notice: notice) }
  }

  /// Pull-to-refresh: the dive and what it names again. The dive on screen stays there, pager
  /// and all, until the answer lands, and when the refresh fails.
  public func refresh() async {
    await reload(diveUUID)
  }

  /// The dive on screen read again in place where it is `uuid`, otherwise a step to it.
  private func reload(_ uuid: UUID, notice: String? = nil) async {
    guard case .loaded(let shown) = phase, shown.uuid == uuid, uuid == diveUUID, !isStepping
    else { return await load(uuid, notice: notice) }
    await load(uuid, refreshing: true, notice: notice)
  }

  /// Whether the server lists a dive to merge this one with, which is what offers *Merge*.
  public var offersMerge: Bool {
    guard let dives = mergeCandidates?.dives, dives.count >= 2 else { return false }
    return dives.contains { $0.uuid == diveUUID }
  }

  /// The merge sheet to open over this dive, or nil while there is nothing to merge with.
  public func mergeModel() -> DiveMergeModel? {
    mergeCandidates.flatMap { DiveMergeModel(session: session, candidates: $0, diveUUID: diveUUID) }
  }

  /// The card below the hero, where the server suggests merging this dive with others.
  public var mergeSuggestion: DiveMergeSuggestion? {
    guard offersMerge, let mergeCandidates else { return nil }
    return DiveMergeSuggestion.of(mergeCandidates)
  }

  /// *Keep them separate*: the server stops suggesting the merge, on this dive and on the others
  /// it is likely one dive with, and the card goes.
  public func keepSeparate() async {
    let uuid = diveUUID
    isKeepingSeparate = true
    keepSeparateError = nil
    defer { isKeepingSeparate = false }
    do {
      let answer = try await session.routedClient().keepDivesSeparate(uuid)
      guard uuid == diveUUID else { return }
      mergeCandidates = answer
      notice = DiveMergeText.keptSeparate
    } catch {
      guard uuid == diveUUID else { return }
      keepSeparateError = APIError(error).message(orElse: DiveMergeText.keepFailed)
    }
  }

  /// A merge from this page landed: the page shows the dive that survived, which is often another
  /// one, read again. The pager and the merge go until the dives around it are read again, since
  /// the ones it absorbed no longer resolve.
  public func merged(_ result: DiveMergeResult) async {
    neighbors = nil
    mergeCandidates = nil
    await reload(
      result.dive.uuid,
      notice: DiveMergeText.merged(
        count: result.removedDiveUuids.count + 1, survivor: result.dive.diveNumber))
  }

  /// Steps to a neighbouring dive in place.
  public func show(_ uuid: UUID) async {
    guard uuid != diveUUID else { return }
    await load(uuid)
  }

  /// The species' photo, or nil when it cannot be had; the card then draws its backdrop.
  public func speciesPhoto(_ uuid: UUID, version: String) async -> Data? {
    await SpeciesPhotos.photo(uuid, version: version, session: session)
  }

  /// `refreshing` reads again the dive on screen, leaving it as it is meanwhile.
  private func load(_ uuid: UUID, refreshing: Bool = false, notice: String? = nil) async {
    generation += 1
    let generation = generation
    if uuid != diveUUID { copyOutlivedRead = false }
    diveUUID = uuid
    if !refreshing { (neighbors, mergeCandidates) = (nil, nil) }
    refreshError = nil
    keepSeparateError = nil
    self.notice = notice
    let onScreen = refreshing || showCached(uuid)
    if !onScreen {
      if case .loaded = phase { isStepping = true } else { phase = .loading }
    }
    defer {
      if generation == self.generation {
        isStepping = false
        copyOutlivedRead = true
        cutShort = Task.isCancelled
      }
    }

    let stores = AccountStores.current(session)
    let client: APIClient
    let dive: DiveReadWithMixtures
    do {
      client = try session.routedClient()
      dive = try await client.dive(uuid)
    } catch {
      guard generation == self.generation else { return }
      skippedForRoute = APIError(error) == .noRoute
      if case .http(status: 404, _) = APIError(error) {
        gone(APIError(error))
        storesForAnswer(fetchedUnder: stores, session: session)?.forgetDive(uuid)
      } else if onScreen {
        refreshError = APIError(error)
      } else {
        phase = .failed(APIError(error))
      }
      return
    }
    guard generation == self.generation else { return }
    skippedForRoute = false
    if !onScreen { (trip, course, contact) = (nil, nil, nil) }
    fetchedAt = nil
    let answeredAt = Date()
    show(dive, at: answeredAt)
    isStepping = false

    async let trip = dive.tripUuid.asyncMap { try? await client.trip($0) }
    async let course = dive.courseUuid.asyncMap { try? await client.course($0) }
    async let contact = dive.contactUuid.asyncMap { try? await client.contact($0) }
    async let neighbors = try? await client.neighbors(ofDive: uuid)
    async let candidates = Self.mergeCandidates(of: dive, client)
    let related = await (trip, course, contact, neighbors, candidates)
    guard generation == self.generation else { return }
    // A record that could not be read stays as shown, where the dive still names it.
    self.trip = (related.0 ?? nil) ?? self.trip.flatMap { $0.uuid == dive.tripUuid ? $0 : nil }
    self.course =
      (related.1 ?? nil) ?? self.course.flatMap { $0.uuid == dive.courseUuid ? $0 : nil }
    self.contact =
      (related.2 ?? nil) ?? self.contact.flatMap { $0.uuid == dive.contactUuid ? $0 : nil }
    self.neighbors = related.3 ?? self.neighbors
    mergeCandidates = dive.recordings.isEmpty ? nil : related.4 ?? mergeCandidates
    // A landed edit read back while the cards loaded is newer than this answer, and stays.
    guard let cache = cacheForAnswer(fetchedUnder: stores, session: session),
      (cache.dive(uuid)?.fetchedAt ?? .distantPast) <= answeredAt
    else { return }
    cache.writeDive(
      AccountCache.Dive(dive: dive, trip: self.trip, course: self.course, contact: self.contact),
      fetchedAt: answeredAt)
  }

  /// Asks nothing for a dive with no recording: the server merges no hand-entered dive and lists
  /// none for one.
  private nonisolated static func mergeCandidates(
    of dive: DiveReadWithMixtures, _ client: APIClient
  ) async -> DiveMergeCandidates? {
    guard !dive.recordings.isEmpty else { return nil }
    return try? await client.mergeCandidates(ofDive: dive.uuid)
  }

  /// Reads the dive again while what is shown is the cache's copy or a failure — now, if a read
  /// was skipped for want of a route that has since appeared, and each time one appears — until
  /// the calling task is cancelled.
  public func followRoute() async {
    if skippedForRoute, session.connectivity.isRouteAvailable { await reread() }
    await session.connectivity.eachRouteAppearance { await reread() }
  }

  func reread() async {
    switch phase {
    case .loaded: if fetchedAt != nil { await load(diveUUID) }
    case .loading, .failed(.http(status: 404, _)): break
    case .failed: await load(diveUUID)
    }
  }

  /// Shows the cached copy of `uuid`, if the phone holds one.
  private func showCached(_ uuid: UUID) -> Bool {
    guard let stores = AccountStores.current(session),
      let entry = stores.cache.dive(uuid)
    else {
      fetchedAt = nil
      return false
    }
    if stores.loaded { stores.cache.touchDive(uuid) }
    (trip, course, contact) = (entry.value.trip, entry.value.course, entry.value.contact)
    fetchedAt = entry.fetchedAt
    show(entry.value.dive, at: entry.fetchedAt)
    return true
  }

  /// Puts `dive` on screen with what the queue still holds for it laid over.
  private func show(_ dive: DiveReadWithMixtures, at answered: Date) {
    base = dive
    baseAt = answered
    guard let stores = AccountStores.current(session) else {
      hasPendingEdit = false
      phase = .loaded(dive)
      return
    }
    OutboxHub.hub(for: stores.directory).observe(self)
    let items = stores.outbox.items()
    if let refused = items.lazy.compactMap({ Self.notFound($0, dive.uuid) }).first {
      gone(.http(status: 404, message: refused.message))
      return
    }
    // A failed edit is the pending screen's to correct or discard; the dive shows without it.
    let updates = items.compactMap { item -> DiveUpdate? in
      guard !item.isFailed, case .updateDive(let target, let update) = item.operation,
        target == .server(dive.uuid)
      else { return nil }
      return update
    }
    hasPendingEdit = !updates.isEmpty
    let shown =
      updates.isEmpty
      ? dive : dive.applying(updates, tables: LookupTables(cache: stores.cache, items: items))
    phase = .loaded(shown ?? dive)
  }

  /// The dive is gone from the server: the page says so, over any copy it was showing.
  private func gone(_ error: APIError) {
    hasPendingEdit = false
    fetchedAt = nil
    refreshError = nil
    phase = .failed(error)
  }

  /// The failure of an edit of `uuid` the server answered 404.
  private static func notFound(_ item: OutboxItem, _ uuid: UUID) -> OutboxFailure? {
    guard case .updateDive(let target, _) = item.operation, target == .server(uuid),
      let failure = item.failure, failure.status == 404
    else { return nil }
    return failure
  }

  /// The queue changed: an edit queued, or one landed — the cache then holds the dive with it,
  /// as read back or, until that read lands, as the edit left it.
  func accountStoresChanged() {
    guard let base, base.uuid == diveUUID, case .loaded = phase else { return }
    if let entry = AccountStores.current(session)?.cache.dive(base.uuid), entry.fetchedAt > baseAt {
      let dive = entry.value.dive
      // The page's own read, unless the edit named another record, which the read-back caches.
      trip = [trip, entry.value.trip].lazy.compactMap { $0 }.first { $0.uuid == dive.tripUuid }
      course = [course, entry.value.course].lazy.compactMap { $0 }
        .first { $0.uuid == dive.courseUuid }
      contact = [contact, entry.value.contact].lazy.compactMap { $0 }
        .first { $0.uuid == dive.contactUuid }
      show(dive, at: entry.fetchedAt)
    } else {
      show(base, at: baseAt)
    }
  }
}

extension Optional where Wrapped: Sendable {
  fileprivate func asyncMap<T: Sendable>(_ transform: (Wrapped) async -> T) async -> T? {
    guard let self else { return nil }
    return await transform(self)
  }
}
