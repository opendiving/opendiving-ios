import Foundation
import Synchronization
import Testing

@testable import OpenDivingKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

@MainActor
struct CheckinSheetModelTests {
  private let origin = ServerOrigin("https://dive.example.org")!

  @Test func aRefreshOutlivesTheTaskThatAskedAndASecondCallerWaitsForIt() async throws {
    let server = try CheckinSheetServer()
    let gate = Gate()
    let transport = HeldDetails(inner: server.transport(), gate: gate)
    let model = CheckinSheetModel(session: Session.stub(origin: origin, transport: transport))

    // The tab asks, the push to the sheet's page cancels its task, and the page asks.
    let tab = Task { await model.refresh() }
    await gate.untilArrived()
    let page = Task { await model.refresh() }
    tab.cancel()
    await gate.open()
    await page.value

    #expect(model.sheet?.name == "Test Diver")
    #expect(model.refreshError == nil)
    #expect(!model.isRefreshing)
    #expect(transport.inner.requests.filter { $0.route == "GET user/checkin-details" }.count == 1)
  }

  @Test func aSavedPortraitIsReadIntoTheKeptSheetAloneAndShown() async throws {
    let server = try CheckinSheetServer()
    let transport = server.transport()
    let session = Session.stub(origin: origin, transport: transport)
    let model = CheckinSheetModel(session: session)
    await model.refresh()
    let refreshed = try #require(model.sheet)
    let version = try #require(refreshed.portrait?.version)

    // The phone keeps an older portrait than the one the account now names.
    let store = try #require(AccountStores.current(session)?.checkinSheet)
    let staging = try store.beginStaging()
    try staging.write(Data("portrait-0".utf8), name: "portrait")
    try store.commit(
      CheckinSheet(
        name: refreshed.name, depthUnits: refreshed.depthUnits, details: refreshed.details,
        totalDives: refreshed.totalDives, maxDepth: refreshed.maxDepth,
        lastDiveStart: refreshed.lastDiveStart,
        portrait: CheckinSheetFile(
          name: "portrait", version: "old", etag: "\"p0\"", contentType: "image/jpeg"),
        cards: [], updatedAt: refreshed.updatedAt))
    server.pictures.withLock { $0["GET user/portrait"] = (Data("portrait-2".utf8), "\"p2\"") }
    model.load()
    let before = transport.requests.count

    await model.portraitSaved()

    #expect(transport.requests.dropFirst(before).map(\.route) == ["GET user/portrait"])
    let portrait = try #require(model.sheet?.portrait)
    #expect(portrait.version == version)
    #expect(model.data(for: portrait) == Data("portrait-2".utf8))
    #expect(model.portrait.storedData == Data("portrait-2".utf8))
  }
}

/// Holds the first `GET user/checkin-details` at the ``Gate``, then fails it as a cancelled
/// request does if the task that sent it has been cancelled meanwhile.
private final class HeldDetails: HTTPTransport {
  let inner: StubTransport
  private let gate: Gate
  private let held = Mutex(false)

  init(inner: StubTransport, gate: Gate) {
    self.inner = inner
    self.gate = gate
  }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    let first =
      request.route == "GET user/checkin-details"
      && held.withLock { held in
        defer { held = true }
        return !held
      }
    if first {
      await gate.pass()
      try Task.checkCancellation()
    }
    return try await inner.send(request)
  }

  func upload(_ request: URLRequest, fromFile file: URL) async throws -> (Data, HTTPURLResponse) {
    try await inner.upload(request, fromFile: file)
  }
}
