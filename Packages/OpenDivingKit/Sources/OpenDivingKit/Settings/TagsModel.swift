import Foundation
import Observation

/// *Preferences*' tags: every one the diver has, with how many dives and sites carry each,
/// renamed in the row and deleted after a confirmation. Both are direct calls, online only;
/// after either every list and page over the account reads again, as after any direct write.
/// The phone's copy shows at once while the tags are read, and stays under ``lastUpdated`` when
/// the read fails.
@MainActor
@Observable
public final class TagsModel: ReloadingListObserver {
  /// Nil until the phone has a copy or the first read lands.
  public private(set) var tags: [TagRead]?
  /// Why the last read failed, shown while there are no tags to show.
  public private(set) var loadFailure: String?
  /// When the phone's copy on screen was fetched, once a read has ended and left it there —
  /// failed, refused for want of a route, or cut short — until one lands in its place. Nil while
  /// the first read behind the copy is on its way, so one that lands never flashes the line
  /// saying how old the copy is.
  public var lastUpdated: Date? { copyOutlivedRead ? fetchedAt : nil }
  /// A read has ended since the copy on screen was shown, without taking its place.
  private var copyOutlivedRead = false
  /// When the cache's copy on screen was fetched; nil once a read has landed.
  private var fetchedAt: Date?
  public let rename = InlineRename<UUID>(maxLength: DiveFormBounds.tagMax)
  /// The tag waiting for the diver to confirm its delete.
  public var confirmingDelete: TagRead?
  public private(set) var deleting: UUID?
  /// Why the last delete failed.
  public private(set) var deleteFailure: String?

  @ObservationIgnored private let session: Session
  @ObservationIgnored var reloading: Task<Void, Never>?

  public init(session: Session) {
    self.session = session
    if let entry = AccountStores.current(session)?.cache.kept(.tags, of: [TagRead].self) {
      tags = entry.value
      fetchedAt = entry.fetchedAt
    }
  }

  /// While a rename or a delete is on its way, neither starts.
  public var isBusy: Bool { rename.isSaving || deleting != nil }

  /// "3 dives", or "3 dives, 1 site" where sites carry it.
  nonisolated public static func usage(_ tag: TagRead) -> String {
    let dives = count(tag.diveCount, "dive")
    return tag.siteCount > 0 ? dives + ", " + count(tag.siteCount, "site") : dives
  }

  nonisolated private static func count(_ n: Int, _ noun: String) -> String {
    "\(n) \(n == 1 ? noun : noun + "s")"
  }

  public static let deleteTitle = "Delete tag"

  public static func deleteMessage(_ tag: TagRead) -> String {
    "Are you sure you want to delete \u{201C}\(tag.name)\u{201D}? The dives and sites carrying"
      + " it keep everything else, but will no longer be filed under it."
  }

  /// Every page of `GET /tags`. With no route nothing is asked for: tags already shown stay,
  /// and without any the screen says it needs a connection; ``followRoute()`` reads again.
  public func load() async {
    defer { copyOutlivedRead = true }
    let stores = AccountStores.current(session)
    do {
      let client = try session.routedClient()
      let tags = try await APIClient.allPages { page, perPage in
        try await client.tags(page: page, itemsPerPage: perPage)
      }
      self.tags = tags
      fetchedAt = nil
      loadFailure = nil
      cacheForAnswer(fetchedUnder: stores, session: session)?.writeKept(tags, .tags)
    } catch is CancellationError {
    } catch {
      loadFailure = APIError(error).message
    }
  }

  /// Reads again each time a route appears, until the calling task is cancelled.
  public func followRoute() async {
    await session.connectivity.eachRouteAppearance { await load() }
  }

  public func saveRename() async {
    guard deleting == nil else { return }
    deleteFailure = nil
    let session = session
    let renamed = await rename.save { uuid, name in
      try await session.routedClient().renameTag(uuid, to: name)
    }
    if renamed { await reloadWithEveryList(on: session) }
  }

  /// Deletes `tag`, the one the confirmation named. It is handed in rather than read from
  /// ``confirmingDelete``, which the dialog clears as it closes, before this runs.
  public func confirmDelete(_ tag: TagRead) async {
    guard !isBusy else { return }
    confirmingDelete = nil
    deleteFailure = nil
    deleting = tag.uuid
    defer { deleting = nil }
    do {
      try await session.routedClient().deleteTag(tag.uuid)
    } catch {
      deleteFailure = APIError(error).message
      return
    }
    await reloadWithEveryList(on: session)
  }

  func accountListsChanged() {
    reloading = Task { await load() }
  }
}
