import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

// The writes a screen waits on. Every other write goes through the outbox, which builds its own
// requests.
extension APIClient {
  // MARK: - People

  /// `POST /person`. The caller chooses the key once per person and keeps it, so a create retried
  /// after a lost reply is the same request, and the server answers it with the person the first
  /// one made rather than making a second.
  public func createPerson(_ person: PersonCreate, idempotencyKey: UUID) async throws
    -> PersonRead
  {
    try await authorizedDecoded(
      PersonRead.self,
      Call(
        method: "POST", path: "person", body: Self.json(person),
        headers: ["Idempotency-Key": Self.wire(idempotencyKey)]))
  }

  // MARK: - Dive drafts

  /// `GET /dive-drafts`, the most recently changed first.
  public func diveDrafts(page: Int, itemsPerPage: Int = listPageSize) async throws
    -> PaginatedListResponse<DiveDraftRead>
  {
    try await authorizedDecoded(
      PaginatedListResponse<DiveDraftRead>.self,
      Call(path: "dive-drafts", query: Self.paging(page, itemsPerPage)))
  }

  /// `GET /dive-draft/{uuid}`.
  public func diveDraft(_ uuid: UUID) async throws -> DiveDraftRead {
    try await authorizedDecoded(DiveDraftRead.self, Call(path: "dive-draft/\(Self.wire(uuid))"))
  }

  // MARK: - Commons proposals

  /// `POST /dive-site/{uuid}/proposals`: proposes the diver's own site as it stands, or a change
  /// to a Commons record. Proposing again on a site replaces what waits.
  @discardableResult
  public func proposeDiveSite(_ uuid: UUID, _ proposal: DiveSiteProposalCreate) async throws
    -> DiveSiteProposalRead
  {
    try await authorizedDecoded(
      DiveSiteProposalRead.self,
      Call(
        method: "POST", path: "dive-site/\(Self.wire(uuid))/proposals", body: Self.json(proposal)))
  }

  /// `POST /dive-site/{uuid}/replace`: moves the diver's site onto a Commons record and deletes
  /// it, answering the record. The site's uuid goes on meaning the record to this account alone.
  public func replaceDiveSite(_ uuid: UUID, with record: UUID) async throws -> DiveSiteRead {
    try await authorizedDecoded(
      DiveSiteRead.self,
      Call(
        method: "POST", path: "dive-site/\(Self.wire(uuid))/replace",
        body: Self.json(DiveSiteReplace(commonsSite: record))))
  }

  /// `PATCH /dive-site-proposal/{uuid}`: whether other divers read the diver's name beside what
  /// the proposal changes in the site's history. A 409 on one declined or withdrawn.
  public func updateDiveSiteProposal(_ uuid: UUID, _ update: DiveSiteProposalUpdate) async throws
    -> DiveSiteProposalRead
  {
    try await authorizedDecoded(
      DiveSiteProposalRead.self,
      Call(
        method: "PATCH", path: "dive-site-proposal/\(Self.wire(uuid))", body: Self.json(update)))
  }

  /// `DELETE /dive-site-proposal/{uuid}`: takes back a proposal while it waits; a 409 on one
  /// already decided or withdrawn.
  public func withdrawDiveSiteProposal(_ uuid: UUID) async throws {
    try await authorizedChecked(
      Call(method: "DELETE", path: "dive-site-proposal/\(Self.wire(uuid))"))
  }

  // MARK: - Species

  /// `POST /species/resolve`: a register hit as a catalog species, whose uuid a sighting can
  /// name. Idempotent.
  public func speciesResolve(aphiaID: Int) async throws -> SpeciesRead {
    try await authorizedDecoded(
      SpeciesRead.self,
      Call(
        method: "POST", path: "species/resolve",
        body: Self.json(SpeciesResolveRequest(aphiaId: aphiaID))))
  }
}
