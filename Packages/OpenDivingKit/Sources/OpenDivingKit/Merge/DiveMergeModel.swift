import Foundation
import Observation

/// The merge sheet, the web's *Merge dives* dialog: the server's run of dives around one dive, the
/// likely pieces of it checked, what the checked dives become, and the merge. Made anew each time
/// the sheet opens, so it starts from the server's group, and a merge that fails leaves the rows
/// as they were.
///
/// Which dive survives is the server's answer — the earliest of those merged — so the first
/// checked row is a forecast, and the page follows whichever dive comes back.
@MainActor
@Observable
public final class DiveMergeModel: Identifiable {
  public let candidates: [DiveMergeCandidate]
  /// The row of the dive the sheet was opened from.
  public let current: Int
  public private(set) var span: DiveMergeSpan
  public private(set) var isMerging = false
  /// Why the last merge wrote nothing.
  public private(set) var mergeError: String?

  @ObservationIgnored private let session: Session

  /// Nil where the dive is not among at least two rows, which offers nothing to merge.
  public init?(session: Session, candidates: DiveMergeCandidates, diveUUID: UUID) {
    guard candidates.dives.count >= 2,
      let current = candidates.dives.firstIndex(where: { $0.uuid == diveUUID })
    else { return nil }
    self.session = session
    self.candidates = candidates.dives
    self.current = current
    span = DiveMergeSpan.initial(candidates.dives, current: current)
  }

  /// The day the list starts on, over its rows.
  public var day: String? { DiveMergeRow.day(candidates) }

  public var rows: [DiveMergeRow] {
    DiveMergeRow.rows(candidates, current: current, span: span, units: session.units)
  }

  public var preview: DiveMergePreview {
    DiveMergePreview.of(candidates, span: span, units: session.units)
  }

  /// What the merge moves and deletes, once there is a merge to make.
  public var consequences: String? {
    span.count < 2
      ? nil
      : DiveMergeText.consequences(
        survivor: candidates[span.first].diveNumber, count: span.count)
  }

  public var canMerge: Bool { !isMerging && span.count >= 2 }

  public func toggle(_ uuid: UUID) {
    guard !isMerging, let index = candidates.firstIndex(where: { $0.uuid == uuid }) else { return }
    span = span.toggling(index, current: current)
  }

  /// Merges the checked dives in one request. The dives it absorbed leave the phone's copies and
  /// every list, and the one that survived replaces its copy; nil, with ``mergeError`` saying why,
  /// where the server merged nothing.
  public func merge() async -> DiveMergeResult? {
    guard canMerge else { return nil }
    isMerging = true
    mergeError = nil
    defer { isMerging = false }
    let before = AccountStores.current(session)
    let uuids = candidates[span.first...span.last].map(\.uuid)
    do {
      let result = try await session.routedClient().mergeDives(uuids)
      storesForAnswer(fetchedUnder: before, session: session)?.forgetMerged(result)
      return result
    } catch {
      mergeError = DiveMergeText.failure(APIError(error), fallback: DiveMergeText.mergeFailed)
      return nil
    }
  }
}
