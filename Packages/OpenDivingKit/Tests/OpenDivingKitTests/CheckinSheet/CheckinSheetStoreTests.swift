import Foundation
import OpenDivingKit
import Synchronization
import Testing

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

@MainActor
struct CheckinSheetStoreTests {
  private let server: CheckinSheetServer
  private let origin = ServerOrigin("https://dive.example.org")!
  /// The account the user fixture is.
  private let account = UUID(uuidString: "01a0a51f-afe3-7363-a0bc-b0d634c35923")!

  init() throws {
    server = try CheckinSheetServer()
  }

  private func signedIn() throws -> (Session, StubTransport, CheckinSheetStore) {
    let transport = server.transport()
    let session = Session.stub(origin: origin, transport: transport)
    return (
      session, transport, CheckinSheetStore(store: session.store, origin: origin, account: account)
    )
  }

  private func refresh(_ session: Session, now: Date = Date()) async throws -> CheckinSheet {
    try await CheckinSheetStore.refresh(with: session, now: now).sheet
  }

  /// Signed in over `route`, which a test switches off and on.
  private func signedIn(over route: RouteSwitch) -> Session {
    Session(
      transport: server.transport(),
      secrets: InMemorySecretStore([origin.description: "refresh"]),
      activeOrigin: InMemoryActiveOriginStore(origin), background: NoBackgroundExecution(),
      connectivity: route,
      applicationSupport: FileManager.default.temporaryDirectory
        .appendingPathComponent("CheckinSheetStoreTests-\(UUID().uuidString)", isDirectory: true),
      userAgent: ClientHarness.userAgent, accessToken: "live")
  }

  /// Everything under the sheet's folder, by relative path.
  private func snapshot(_ session: Session) throws -> [String: Data] {
    let root = session.store.directory(for: origin)
    var files: [String: Data] = [:]
    let paths = FileManager.default.subpaths(atPath: root.path) ?? []
    for path in paths {
      let url = root.appendingPathComponent(path)
      var isDirectory: ObjCBool = false
      _ = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
      if !isDirectory.boolValue { files[path] = try Data(contentsOf: url) }
    }
    return files
  }

  @Test func theFirstRefreshReadsEverythingAndStoresTheBytes() async throws {
    let (session, transport, store) = try signedIn()
    let sheet = try await refresh(session)

    #expect(
      transport.requests.map(\.route) == [
        "GET user", "GET people", "GET user/checkin-details", "GET user/dive-stats", "GET dives",
        "GET certifications", "GET user/portrait",
        "GET course/01a0a5da-6c85-770b-a009-8c7b4044c060",
        "GET contact/01a0d9e9-bdd0-793a-829f-5dc90613f84f",
        CheckinSheetServer.frontRoute, CheckinSheetServer.backRoute,
      ])
    #expect(transport.requests.allSatisfy { $0.value(forHTTPHeaderField: "If-None-Match") == nil })
    let dives = try #require(transport.requests.first { $0.route == "GET dives" }?.url)
    #expect(dives.query?.contains("items_per_page=1") == true)

    #expect(sheet.name == "Test Diver")
    #expect(sheet.totalDives == 532)
    #expect(sheet.lastDiveStart == DiveTimestamp(wireValue: "2026-10-02T14:19:52.810000+03:00"))
    let first = try #require(sheet.cards.first)
    #expect(first.courseName == "Solo Diver")
    #expect(first.diveCenterName == "Big Blue Tech")
    #expect(first.instructorName == "Ivy Instructor")
    #expect(first.back == nil)
    #expect(
      sheet.cards.map(\.certification.uuid.uuidString).map { $0.lowercased() } == [
        CheckinSheetServer.firstCard, CheckinSheetServer.secondCard,
      ])

    #expect(store.load() == sheet)
    let portrait = try #require(sheet.portrait)
    #expect(store.data(for: portrait) == Data("portrait-1".utf8))
    #expect(store.data(for: try #require(first.front)) == Data("front-1".utf8))
    #expect(store.data(for: try #require(sheet.cards[1].back)) == Data("back-1".utf8))
    #expect(first.front?.name == CheckinSheetServer.frontUUID)
  }

  @Test func aSecondRefreshAsksConditionallyAndKeepsTheBytesOnA304() async throws {
    let (session, transport, store) = try signedIn()
    _ = try await refresh(session)
    let before = transport.requests.count
    let sheet = try await refresh(session, now: Date(timeIntervalSince1970: 2_000_000_000))

    let second = transport.requests.dropFirst(before)
    let conditional = second.compactMap { $0.value(forHTTPHeaderField: "If-None-Match") }
    #expect(conditional.sorted() == ["\"b1\"", "\"f1\"", "\"p1\""])
    #expect(sheet.updatedAt == Date(timeIntervalSince1970: 2_000_000_000))
    #expect(store.data(for: try #require(sheet.portrait)) == Data("portrait-1".utf8))
    #expect(store.data(for: try #require(sheet.cards[0].front)) == Data("front-1".utf8))
    #expect(store.data(for: try #require(sheet.cards[1].back)) == Data("back-1".utf8))
  }

  @Test func aReplacedPictureIsFetchedAnew() async throws {
    let (session, _, store) = try signedIn()
    _ = try await refresh(session)
    server.pictures.withLock {
      $0[CheckinSheetServer.frontRoute] = (Data("front-2".utf8), "\"f2\"")
    }
    let sheet = try await refresh(session)
    let front = try #require(sheet.cards[0].front)
    #expect(front.etag == "\"f2\"")
    #expect(store.data(for: front) == Data("front-2".utf8))
  }

  @Test func aFailedLastSideLeavesTheCachedSheetByteForByte() async throws {
    let (session, _, store) = try signedIn()
    let cached = try await refresh(session)
    let before = try snapshot(session)
    server.pictures.withLock {
      $0[CheckinSheetServer.frontRoute] = (Data("front-2".utf8), "\"f2\"")
    }
    server.failing.withLock { _ = $0.insert(CheckinSheetServer.backRoute) }

    await #expect(throws: APIError.self) { try await refresh(session) }
    #expect(try snapshot(session) == before)
    #expect(store.load() == cached)
  }

  @Test func aGoneCourseOrCentreLeavesItsRowOut() async throws {
    let server = server
    let gone = StubTransport { request in
      request.route.hasPrefix("GET course/") || request.route.hasPrefix("GET contact/")
        ? .json(#"{"detail":"Not found"}"#, status: 404)
        : try server.answer(request)
    }
    let session = Session.stub(origin: origin, transport: gone)
    let sheet = try await refresh(session)
    #expect(sheet.cards[0].courseName == nil)
    #expect(sheet.cards[0].diveCenterName == nil)
    #expect(sheet.cards[0].instructorName == "Ivy Instructor")
  }

  @Test func theSheetSurvivesSignOutAndGoesWithForget() async throws {
    let (session, _, _) = try signedIn()
    let model = CheckinSheetModel(session: session)
    await model.refresh()
    let refreshed = try #require(model.sheet)
    #expect(model.lastUpdated == nil)

    try await session.signOut()
    #expect(session.state == .signingIn(origin))
    #expect(session.user == nil)
    let signedOut = CheckinSheetModel(session: session)
    signedOut.load()
    #expect(signedOut.sheet == refreshed)
    #expect(!signedOut.isSignedIn)
    // Signed out the sheet can only be the phone's copy.
    #expect(signedOut.lastUpdated == refreshed.updatedAt)
    #expect(signedOut.content?.diving[1] == Figure(label: "Max depth", value: "47.42 m"))

    try session.forget(origin)
    let forgotten = CheckinSheetModel(session: session)
    forgotten.load()
    #expect(forgotten.sheet == nil)
    #expect(!session.hasState(origin))
  }

  @Test func anotherAccountSignedInSeesNoneOfTheLastOnesSheet() async throws {
    let accountB = UUID(uuidString: "01a0a51f-afe3-7363-a0bc-b0d634c3592b")!
    let userB = try KitFixture.text("user")
      .replacingOccurrences(
        of: account.uuidString.lowercased(), with: accountB.uuidString.lowercased()
      )
      .replacingOccurrences(of: "Test Diver", with: "Other Diver")
    let outcome = try KitFixture.text("auth-outcome-authenticated")
    let signedInAsB = Switch()
    let server = server
    let transport = StubTransport { request in
      switch request.route {
      case "GET user" where signedInAsB.isOn: return .json(userB)
      case "POST auth/email/request":
        return .json(#"{"message":"Check your email.","request_id":"\#(UUID().uuidString)"}"#)
      case "POST auth/email/verify-code":
        return .json(outcome, headers: ["Set-Cookie": "refresh_token=fresh; Path=/"])
      default: return try server.answer(request)
      }
    }
    let session = Session.stub(origin: origin, transport: transport)
    let first = CheckinSheetModel(session: session)
    await first.refresh()
    let sheetA = try #require(first.sheet)

    try await session.signOut()
    signedInAsB.isOn = true
    let request = try await session.requestCode(email: "other@example.com")
    _ = try await session.verifyCode(requestID: request, code: "123456")
    let model = CheckinSheetModel(session: session)
    model.load()
    #expect(model.sheet == nil)

    await model.refresh()
    #expect(model.sheet?.name == "Other Diver")
    #expect(model.data(for: try #require(model.sheet?.portrait)) == Data("portrait-1".utf8))
    let store = session.store
    #expect(CheckinSheetStore(store: store, origin: origin, account: account).load() == sheetA)
    #expect(
      CheckinSheetStore(store: store, origin: origin, account: accountB).load() == model.sheet)
  }

  @Test func signedOutTheModelAsksNothing() async throws {
    let (session, transport, _) = try signedIn()
    try await session.signOut()
    let before = transport.requests.count
    let model = CheckinSheetModel(session: session)
    await model.refresh()
    #expect(transport.requests.count == before)
    #expect(model.refreshError == nil)
  }

  @Test func aFailedRefreshKeepsTheSheetAndSaysWhy() async throws {
    let (session, _, _) = try signedIn()
    let model = CheckinSheetModel(session: session)
    await model.refresh()
    let cached = try #require(model.sheet)
    server.failing.withLock { _ = $0.insert("GET user/dive-stats") }

    await model.refresh()
    #expect(model.sheet == cached)
    #expect(model.refreshError != nil)
    // Online it says why, not how old: a refresh can still replace it.
    #expect(model.lastUpdated == nil)
    #expect(!model.isRefreshing)
  }

  @Test func theSheetSaysHowOldItIsOnlyWithoutARoute() async throws {
    let route = RouteSwitch(available: true)
    let session = signedIn(over: route)
    let model = CheckinSheetModel(session: session)
    await model.refresh()
    let refreshed = try #require(model.sheet)
    #expect(model.lastUpdated == nil)

    // Shown again from the phone's copy, it says nothing before a refresh has ended.
    let shownAgain = CheckinSheetModel(session: session)
    shownAgain.load()
    #expect(shownAgain.sheet == refreshed)
    #expect(shownAgain.lastUpdated == nil)

    // With the route gone the sheet is the phone's copy, before any refresh says so.
    route.isRouteAvailable = false
    #expect(shownAgain.lastUpdated == refreshed.updatedAt)
    await shownAgain.refresh()
    #expect(shownAgain.lastUpdated == refreshed.updatedAt)
    #expect(shownAgain.refreshError == nil)

    route.isRouteAvailable = true
    await shownAgain.refresh()
    #expect(shownAgain.lastUpdated == nil)
  }
}

/// A flag a stub's answers read, which the test turns on.
private final class Switch: Sendable {
  private let on = Mutex(false)
  var isOn: Bool {
    get { on.withLock { $0 } }
    set { on.withLock { $0 = newValue } }
  }
}
