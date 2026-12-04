import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

// None of these is queued: a merge is answered with the dive that survived, which only the server
// knows, and the list a merge is picked from is the server's reading of the log as it stands.
extension APIClient {
  /// `GET /dive/{uuid}/merge-candidates`.
  public func mergeCandidates(ofDive uuid: UUID) async throws -> DiveMergeCandidates {
    try await authorizedDecoded(
      DiveMergeCandidates.self, Call(path: "dive/\(Self.wire(uuid))/merge-candidates"))
  }

  /// `POST /dives/merge`. Not reversible: every dive but the earliest is deleted.
  public func mergeDives(_ uuids: [UUID]) async throws -> DiveMergeResult {
    try await authorizedDecoded(
      DiveMergeResult.self,
      Call(
        method: "POST", path: "dives/merge",
        body: Self.json(DiveMergeRequest(diveUuids: uuids))))
  }

  /// `POST /dive/{uuid}/keep-separate`, answered with the candidates as they now stand.
  public func keepDivesSeparate(_ uuid: UUID) async throws -> DiveMergeCandidates {
    try await authorizedDecoded(
      DiveMergeCandidates.self, Call(method: "POST", path: "dive/\(Self.wire(uuid))/keep-separate"))
  }
}
