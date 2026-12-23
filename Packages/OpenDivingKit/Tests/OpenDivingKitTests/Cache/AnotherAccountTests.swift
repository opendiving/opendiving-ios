import Foundation
import Testing

@testable import OpenDivingKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// A sign-in to a second account on the same server: nothing the phone keeps for the first is
/// shown under the second's token, nor anything fetched for the first kept for the second.
@MainActor
struct AnotherAccountTests {
  private func dives(_ session: Session) -> PagedList<DiveListItem> {
    PagedList(session: session, cache: .dives) { client, page, perPage in
      try await client.dives(page: page, itemsPerPage: perPage)
    }
  }

  private func signIn(_ world: OutboxWorld, as account: UUID) async throws {
    world.server.signIn(as: account)
    let request = try await world.session.requestCode(email: "diver@example.com")
    _ = try await world.session.verifyCode(requestID: request, code: "123456")
  }

  /// Account A loaded and kept its first page of dives, then signed out; B signed in by code,
  /// its account not loaded yet.
  private func signedInAsBAfterA() async throws -> OutboxWorld {
    let world = try OutboxWorld()
    try await world.load()
    await dives(world.session).load()
    #expect(world.cacheA.pages("dives", of: DiveListItem.self) != nil)
    try await world.session.signOut()
    try await signIn(world, as: OutboxServer.accountB)
    return world
  }

  @Test func theStoresAreTheSignedInSessionsOwnAccount() async throws {
    let world = try await signedInAsBAfterA()
    // The pointer still names A, whom nothing says this token is.
    #expect(world.session.store.lastAccount(for: OutboxServer.origin) == OutboxServer.accountA)
    #expect(AccountStores.current(world.session) == nil)

    try await world.load()
    let loaded = try #require(AccountStores.current(world.session))
    #expect(loaded.account == OutboxServer.accountB)
    #expect(loaded.loaded && !loaded.marked)

    // A cold start knows its account as it last read it, before reading it again.
    let relaunched = try world.relaunched()
    let remembered = try #require(AccountStores.current(relaunched.session))
    #expect(remembered.account == OutboxServer.accountB)
    #expect(remembered.marked && !remembered.loaded)

    try await relaunched.session.signOut()
    let signedOut = try #require(AccountStores.current(relaunched.session))
    #expect(signedOut.account == OutboxServer.accountB)
    #expect(!signedOut.marked && !signedOut.loaded)
  }

  @Test func aListShowsNoneOfTheLastAccountsDivesWhileItsPageIsOnItsWay() async throws {
    let world = try await signedInAsBAfterA()
    let gate = Gate()
    world.server.override { request, _ in
      if request.route == "GET dives" { await gate.pass() }
      return nil
    }
    let list = dives(world.session)
    let loading = Task { await list.load() }
    await gate.untilArrived()
    #expect(list.items.isEmpty)
    #expect(list.phase == .loading)
    await gate.open()
    await loading.value
    #expect(list.phase == .loaded)
    #expect(list.fetchedAt == nil)
  }

  @Test func aPageFetchedForOneAccountIsNotKeptForTheNext() async throws {
    let first = try OutboxWorld()
    try await first.load()
    // A relaunch: account A as last read, not loaded yet.
    let world = try first.relaunched()
    let gate = Gate()
    world.server.override { request, index in
      if request.route == "GET dives", index == 0 { await gate.pass() }
      return nil
    }
    let list = dives(world.session)
    let loading = Task { await list.load() }
    await gate.untilArrived()

    try await world.session.signOut()
    try await signIn(world, as: OutboxServer.accountB)
    try await world.session.loadAccount()
    await gate.open()
    await loading.value

    let cacheB = AccountCache(
      store: world.session.store, origin: OutboxServer.origin, account: OutboxServer.accountB)
    #expect(cacheB.pages("dives", of: DiveListItem.self) == nil)
  }

  @Test func aSignInForgetsTheAccountRememberedBeforeIt() async throws {
    let first = try OutboxWorld()
    try await first.load()
    // The token gone without the session ending, as from a Keychain that lost it: the account
    // it read is still remembered.
    let tokenless = try OutboxWorld(server: first.server, root: first.root, token: nil)
    let store = tokenless.session.store
    #expect(store.rememberedUser(for: OutboxServer.origin)?.uuid == OutboxServer.accountA)

    try await signIn(tokenless, as: OutboxServer.accountB)
    #expect(store.rememberedUser(for: OutboxServer.origin) == nil)
    #expect(AccountStores.current(tokenless.session) == nil)

    let relaunched = try OutboxWorld(server: first.server, root: first.root, token: "fresh")
    #expect(relaunched.session.user == nil)
    #expect(AccountStores.current(relaunched.session) == nil)
  }

  @Test func theInboxShowsNoneOfTheLastAccountsFiles() async throws {
    let world = try OutboxWorld()
    try await world.load()
    try await world.session.signOut()
    let model = InboxModel(session: world.session)
    let shared = SharedFiles()
    #expect(
      model.receive([try shared.make("a.fit")], moving: true)
        == .kept(account: OutboxServer.accountA, signedIn: false, failed: 0))
    #expect(model.files.map(\.filename) == ["a.fit"])

    try await signIn(world, as: OutboxServer.accountB)
    model.sessionChanged()
    #expect(model.files.isEmpty)
    #expect(
      model.receive([try shared.make("b.fit")], moving: true)
        == .notKept(InboxModel.accountLoadingSentence))

    try await world.session.loadAccount()
    model.sessionChanged()
    #expect(model.files.isEmpty)
    let inboxA = InboxStore(
      store: world.session.store, origin: OutboxServer.origin, account: OutboxServer.accountA)
    #expect(inboxA.load().files.map(\.filename) == ["a.fit"])
  }

  @Test func theSheetAServerKeptBeforeItWasAnAccountsIsRemoved() throws {
    let world = try OutboxWorld()
    let store = world.session.store
    let server = store.directory(for: OutboxServer.origin)
    let account = store.directory(for: OutboxServer.origin, account: OutboxServer.accountA)
    for directory in [server, account] {
      let files = directory.appendingPathComponent("CheckinSheet/files", isDirectory: true)
      try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
      try Data("{}".utf8).write(to: files.appendingPathComponent("portrait"))
    }
    let staging = server.appendingPathComponent("CheckinSheet.staging", isDirectory: true)
    try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)

    _ = try OutboxWorld(server: world.server, root: world.root)

    let exists = { (url: URL) in FileManager.default.fileExists(atPath: url.path) }
    #expect(!exists(server.appendingPathComponent("CheckinSheet")))
    #expect(!exists(staging))
    #expect(exists(account.appendingPathComponent("CheckinSheet/files/portrait")))
  }
}
