import Foundation

/// Dives of one walk as an archive on the phone, waiting to be imported: those the walk kept
/// since its archive before, or those that waited for a time zone. The only copy of them until
/// the server has answered for it.
public struct DownloadArchive: Codable, Hashable, Sendable, Identifiable {
  /// Why the archive is not sent again by itself.
  public enum Refusal: Codable, Hashable, Sendable {
    /// The server refused it, in its own sentence where it gave one.
    case server(message: String?)
    /// The server answered with a pending import: it cannot apply an import in one request.
    case notAppliedAtOnce
  }

  public let id: UUID
  /// The upload's `Idempotency-Key`, one for these files however often they are sent: a repeat
  /// answers the import the first attempt made.
  public let key: UUID
  public let filename: String
  public let summary: DownloadSummary
  /// The record of the computer it came from, ``DiveComputerRecord/id``.
  public let record: String
  /// The dives it holds, by their derived uuids.
  public let dives: [UUID]
  /// Kept while signed in before the account had loaded, under the account the session last
  /// read: it moves if the load names another.
  public var receivedBeforeAccountKnown: Bool
  public var refusal: Refusal?
  /// The diver has been told the dives were downloaded and wait — for a route or a sign-in.
  public var announced: Bool
  /// The walk it was cut from, whose archives the diver hears of together once it has ended;
  /// nil for one that is a download of its own.
  public let walk: UUID?
  /// Its place among its walk's archives, which go up in that order.
  public let part: Int?
  /// What the computer's list said of each of its dives, by the dive's uuid; nil for an archive
  /// an earlier build kept.
  public let facts: [UUID: ListedDiveFacts]?
  /// Its dives the logbook holds without the computer's original download, by their uuids, each
  /// with the logbook's dive that holds it; nil for an archive an earlier build kept.
  public let updating: [UUID: UUID]?

  init(
    id: UUID = UUID(), key: UUID = UUID(), filename: String, summary: DownloadSummary,
    record: String, dives: [UUID], receivedBeforeAccountKnown: Bool, refusal: Refusal? = nil,
    announced: Bool = false, walk: UUID? = nil, part: Int? = nil,
    facts: [UUID: ListedDiveFacts]? = nil, updating: [UUID: UUID]? = nil
  ) {
    self.id = id
    self.key = key
    self.filename = filename
    self.summary = summary
    self.record = record
    self.dives = dives
    self.receivedBeforeAccountKnown = receivedBeforeAccountKnown
    self.refusal = refusal
    self.announced = announced
    self.walk = walk
    self.part = part
    self.facts = facts
    self.updating = updating
  }

  /// What the diver hears of together: its walk's archives, or it alone.
  var group: UUID { walk ?? id }
}

/// A walk's dives as they arrive, kept until they become an archive: a walk under way, one an
/// ended process left behind, or dives that wait for the diver's time zone.
struct KeptWalk: Codable, Hashable, Sendable, Identifiable {
  let id: UUID
  /// The computer's record, once the walk identified it.
  var record: String?
  /// The zone the watch reported, by identifier, and its offset where the identifier does not
  /// name a zone this platform knows.
  var watchZone: String?
  var watchZoneSeconds: Int?
  var receivedBeforeAccountKnown: Bool
  /// When the walk began: its dives' moment in the archive's names.
  var startedAt: Date
  /// The dives wait for the diver's answer to the time-zone question.
  var heldForZone: Bool
  /// The diver has been told they wait.
  var announced: Bool
  var dives: [KeptDive]
  /// The dives the walk takes because the logbook holds them without the computer's original
  /// download, by their uuids, each with the logbook's dive that holds it; nil for a walk an
  /// earlier build kept, or one that takes none.
  var updating: [UUID: UUID]?

  var zone: TimeZone? {
    get {
      watchZone.flatMap(TimeZone.init(identifier:))
        ?? watchZoneSeconds.flatMap(TimeZone.init(secondsFromGMT:))
    }
    set {
      watchZone = newValue?.identifier
      watchZoneSeconds = newValue?.secondsFromGMT()
    }
  }
}
