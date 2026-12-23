import Foundation
import OpenDivingKit
import Testing

/// Which inbox a file handed to the app lands in, and when it lands in none.
@MainActor
struct InboxIntakeTests {
  private let root = FileManager.default.temporaryDirectory
    .appendingPathComponent("InboxIntakeTests-\(UUID().uuidString)", isDirectory: true)
  private let shared = SharedFiles()
  private let origin = ImportServer.origin

  private func session(_ server: ImportServer, signedIn: Bool = true, activeServer: Bool = true)
    -> Session
  {
    Session(
      transport: server,
      secrets: InMemorySecretStore(signedIn ? [origin.description: "refresh"] : [:]),
      activeOrigin: InMemoryActiveOriginStore(activeServer ? origin : nil),
      background: NoBackgroundExecution(), applicationSupport: root,
      userAgent: ClientHarness.userAgent, accessToken: "live")
  }

  private func inbox(_ session: Session, _ account: UUID) -> InboxStore.Contents {
    InboxStore(store: session.store, origin: origin, account: account).load()
  }

  @Test func twoFilesOfOneNameLandAsTwo() async throws {
    let server = try ImportServer()
    let session = session(server)
    try await session.loadAccount()
    let model = InboxModel(session: session)

    let intake = model.receive(
      [try shared.make("dive.fit", bytes: "one"), try shared.make("dive.fit", bytes: "two")],
      moving: true)
    await model.settled()

    #expect(intake == .kept(account: ImportServer.accountA, signedIn: true, failed: 0))
    let files = inbox(session, ImportServer.accountA).files
    #expect(files.map(\.filename) == ["dive.fit", "dive.fit"])
    #expect(Set(files.map(\.id)).count == 2)
    let store = InboxStore(store: session.store, origin: origin, account: ImportServer.accountA)
    #expect(
      try files.map { String(decoding: try Data(contentsOf: store.url(for: $0)), as: UTF8.self) }
        == ["one", "two"])
    #expect(server.uploads == [["dive.fit", "dive.fit"]])
  }

  @Test func aFileBeforeTheLoadIsMarkedAndMovesToTheAccountTheLoadNames() async throws {
    let server = try ImportServer()
    try await session(server).loadAccount()  // the pointer now names A

    // A relaunch: signed in, the account not loaded yet.
    let session = session(server)
    let model = InboxModel(session: session)
    let intake = model.receive([try shared.make("early.fit")], moving: true)
    await model.settled()

    #expect(intake == .kept(account: ImportServer.accountA, signedIn: true, failed: 0))
    #expect(inbox(session, ImportServer.accountA).files.map(\.receivedBeforeAccountKnown) == [true])

    server.signIn(as: ImportServer.accountB)
    try await session.loadAccount()
    model.sessionChanged()
    await model.settled()

    #expect(inbox(session, ImportServer.accountA).files.isEmpty)
    let moved = inbox(session, ImportServer.accountB).files
    #expect(moved.map(\.filename) == ["early.fit"])
    #expect(moved.map(\.receivedBeforeAccountKnown) == [false])
  }

  @Test func aLoadNamingTheSameAccountClearsTheMark() async throws {
    let server = try ImportServer()
    try await session(server).loadAccount()
    let session = session(server)
    let model = InboxModel(session: session)
    model.receive([try shared.make("early.fit")], moving: true)

    try await session.loadAccount()
    model.sessionChanged()
    await model.settled()

    #expect(
      inbox(session, ImportServer.accountA).files.map(\.receivedBeforeAccountKnown) == [false])
  }

  @Test func withNoPointerYetAFileIsKeptNowhere() async throws {
    let server = try ImportServer()
    let session = session(server)
    let model = InboxModel(session: session)
    let file = try shared.make("first.fit")

    #expect(model.receive([file], moving: true) == .notKept(InboxModel.accountLoadingSentence))
    #expect(FileManager.default.fileExists(atPath: file.path))
    #expect(!FileManager.default.fileExists(atPath: session.store.directory(for: origin).path))
  }

  @Test func withNoServerOrNoAccountAFileIsKeptNowhere() async throws {
    let server = try ImportServer()
    let none = InboxModel(session: session(server, activeServer: false))
    #expect(
      none.receive([try shared.make("a.fit")], moving: true)
        == .notKept(InboxModel.noAccountSentence))
    let signedOut = InboxModel(session: session(server, signedIn: false))
    #expect(
      signedOut.receive([try shared.make("a.fit")], moving: true)
        == .notKept(InboxModel.noAccountSentence))
  }

  @Test func signedOutAShareWaitsInTheLastAccountsInbox() async throws {
    let server = try ImportServer()
    try await session(server).loadAccount()
    let session = session(server, signedIn: false)
    let model = InboxModel(session: session)

    let intake = model.receive([try shared.make("boat.fit")], moving: false)
    model.sessionChanged()
    await model.settled()

    #expect(intake == .kept(account: ImportServer.accountA, signedIn: false, failed: 0))
    #expect(
      inbox(session, ImportServer.accountA).files.map(\.receivedBeforeAccountKnown) == [false])
  }

  @Test func aSessionEndingBeforeTheLoadClearsTheMark() async throws {
    let server = try ImportServer()
    try await session(server).loadAccount()
    let model = InboxModel(session: session(server))
    model.receive([try shared.make("early.fit")], moving: true)

    let after = session(server, signedIn: false)
    InboxModel(session: after).sessionChanged()

    #expect(inbox(after, ImportServer.accountA).files.map(\.receivedBeforeAccountKnown) == [false])
  }

  @Test func aMoveCutShortFinishesOnTheNextLoad() async throws {
    let server = try ImportServer()
    try await session(server).loadAccount()
    let session = session(server)
    let model = InboxModel(session: session)
    model.receive([try shared.make("early.fit", bytes: "whole")], moving: true)
    let file = try #require(inbox(session, ImportServer.accountA).files.first)

    // The app was ended with part of the bytes in the next account's inbox.
    let next = InboxStore(store: session.store, origin: origin, account: ImportServer.accountB)
    try FileManager.default.createDirectory(
      at: next.url(for: file).deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("wh".utf8).write(to: next.url(for: file))

    server.signIn(as: ImportServer.accountB)
    try await session.loadAccount()
    model.sessionChanged()
    await model.settled()

    #expect(inbox(session, ImportServer.accountA).files.isEmpty)
    let moved = inbox(session, ImportServer.accountB).files
    #expect(moved.map(\.id) == [file.id])
    #expect(try Data(contentsOf: next.url(for: file)) == Data("whole".utf8))
  }

  @Test func aFileThePhoneCouldNotKeepIsCounted() async throws {
    let server = try ImportServer()
    let session = session(server)
    try await session.loadAccount()
    let model = InboxModel(session: session)
    let gone = root.appendingPathComponent("gone.fit")

    let intake = model.receive([try shared.make("dive.fit"), gone], moving: true)
    #expect(intake == .kept(account: ImportServer.accountA, signedIn: true, failed: 1))
    #expect(ImportText.someNotKept(1, of: 2) == "1 of 2 files could not be kept on this phone.")
    guard case .notKept(let sentence) = model.receive([gone], moving: true) else {
      Issue.record("A file that is not there was kept")
      return
    }
    #expect(sentence.hasPrefix("The file could not be kept on this phone. "))
    await model.settled()
  }

  @Test func whatWaitsToBeImportedIsWhatForgettingTheServerLoses() async throws {
    let server = try ImportServer()
    try await session(server).loadAccount()
    let session = session(server, signedIn: false)
    InboxModel(session: session).receive(
      [try shared.make("a.fit"), try shared.make("b.fit")], moving: true)
    let summary = OutboxStore.summary(store: session.store, origin: origin)
    #expect(summary.files == 2)
    #expect(
      KeptText.forgetMessage(summary)
        == "2 files to import have not been saved to the server and will be lost.")
  }
}
