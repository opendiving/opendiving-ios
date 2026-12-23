import Foundation
import Observation

/// *Preferences*' tags: every one the diver has, with how many dives and sites carry each,
/// renamed in the row and deleted after a confirmation. Both are direct calls, online only;
/// after either every list and page over the account reads again, as after any direct write.
@MainActor
@Observable
public final class TagsModel: ReloadingListObserver {
  /// Every page of `GET /tags`.
  public let list: OptionalList<[TagRead]>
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
    list = OptionalList(session: session, kept: .tags) { client in
      try await APIClient.allPages { page, perPage in
        try await client.tags(page: page, itemsPerPage: perPage)
      }
    }
  }

  /// While a rename or a delete is on its way, neither starts.
  public var isBusy: Bool { rename.isSaving || deleting != nil }

  /// "3 dives", or "3 dives, 1 site" where sites carry it.
  nonisolated public static func usage(_ tag: TagRead) -> String {
    let dives = NumberText.count(tag.diveCount, "dive")
    return tag.siteCount > 0 ? dives + ", " + NumberText.count(tag.siteCount, "site") : dives
  }

  /// The web's sentence for tags that could not be read.
  public static let loadFailed = "Your tags could not be loaded."

  public static let deleteTitle = "Delete tag"

  public static func deleteMessage(_ tag: TagRead) -> String {
    "Are you sure you want to delete \u{201C}\(tag.name)\u{201D}? The dives and sites carrying"
      + " it keep everything else, but will no longer be filed under it."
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
    reloading = Task { await list.load() }
  }
}
