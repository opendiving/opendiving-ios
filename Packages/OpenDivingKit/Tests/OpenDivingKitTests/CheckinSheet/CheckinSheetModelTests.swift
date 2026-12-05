import Foundation
import Testing

@testable import OpenDivingKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

@MainActor
struct CheckinSheetModelTests {
  private let origin = ServerOrigin("https://dive.example.org")!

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
