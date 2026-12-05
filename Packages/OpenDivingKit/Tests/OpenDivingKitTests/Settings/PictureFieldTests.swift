import Foundation
import Testing

@testable import OpenDivingKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// The two pictures: the profile picture sent as it is chosen, the portrait as a field of its
/// form — what each edit sends, what a refusal says, and where the new picture shows afterwards.
@MainActor
struct PictureFieldTests {
  private let origin = ClientHarness.origin
  private let root = FileManager.default.temporaryDirectory
    .appendingPathComponent("PictureFieldTests-\(UUID().uuidString)", isDirectory: true)
  private let today = CalendarDate(year: 2026, month: 11, day: 10)!
  private let photo = PictureSource(data: Data("the photo".utf8), width: 3024, height: 4032)
  private let square = PictureCrop(x: 0, y: 504, width: 3024, height: 3024)
  private let portraitCrop = PictureCrop(x: 0, y: 72, width: 3024, height: 3888)

  private func loaded(
    _ server: SettingsServer, connectivity: SettingsConnectivity = SettingsConnectivity()
  ) async throws -> Session {
    let session = Session(
      transport: server, secrets: InMemorySecretStore([origin.description: "refresh-0"]),
      activeOrigin: InMemoryActiveOriginStore(origin), background: NoBackgroundExecution(),
      connectivity: connectivity, applicationSupport: root, userAgent: ClientHarness.userAgent)
    try await session.loadAccount()
    return session
  }

  private func sent(_ server: SettingsServer, after count: Int) -> [String] {
    server.requests.dropFirst(count).map(\.route)
  }

  private func body(_ server: SettingsServer, _ route: String) -> URLRequest? {
    server.requests.last { $0.route == route }
  }

  private func json(_ text: String) throws -> JSONValue {
    try JSONValue.parse(Data(text.utf8))
  }

  private func replace(_ crop: PictureCrop) -> PictureEdit {
    .replace(photo, filename: "avatar.jpg", type: .jpeg, crop: crop)
  }

  // MARK: - Account

  @Test func onAccountAPictureIsSentAtOnceAndEveryScreenReadsTheNewOne() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    let picture = PictureFieldModel(kind: .avatar, session: session)
    let before = server.requests.count

    #expect(await picture.save(replace(square)) == nil)

    #expect(sent(server, after: before) == ["PUT user/avatar", "GET user"])
    let upload = String(
      decoding: try #require(body(server, "PUT user/avatar")?.httpBody), as: UTF8.self)
    #expect(upload.contains(#"name="file"; filename="avatar.jpg""#))
    #expect(upload.contains("Content-Type: image/jpeg\r\n\r\nthe photo\r\n"))
    let crop = try #require(SettingsServer.formCrop(Data(upload.utf8)))
    #expect(
      try JSONValue.parse(JSONSerialization.data(withJSONObject: crop))
        == (try json(#"{"x":0,"y":504,"width":3024,"height":3024}"#)))
    #expect(session.user?.avatarSha256 == "uploaded-avatar")
    #expect(session.user?.avatarCrop == square)
    #expect(picture.edit == nil)
    #expect(picture.hasPicture)
  }

  @Test func aRefusedPictureIsDroppedAndSaysWhy() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    server.fail(
      "PUT user/avatar",
      with: .json(
        #"{"detail":"That picture would take you past your storage limit."}"#, status: 413))
    let picture = PictureFieldModel(kind: .avatar, session: session)

    #expect(
      await picture.save(replace(square))
        == "Your profile picture did not save. That picture would take you past your storage"
        + " limit.")
    #expect(picture.edit == nil)
    #expect(picture.showsStored)
  }

  @Test func offlineNothingIsSentAndThePictureSaysThereIsNoConnection() async throws {
    let server = try SettingsServer()
    let connectivity = SettingsConnectivity()
    let session = try await loaded(server, connectivity: connectivity)
    connectivity.isRouteAvailable = false
    let picture = PictureFieldModel(kind: .avatar, session: session)
    let before = server.requests.count

    #expect(
      await picture.save(replace(square))
        == "Your profile picture did not save. \(APIError.noRoute.message)")
    #expect(server.requests.count == before)
  }

  @Test func aPictureTakenWhoseReadFailedShowsUntilTheAccountIsRead() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    let picture = PictureFieldModel(kind: .avatar, session: session)
    server.fail("GET user", with: .json(#"{"detail":"Down"}"#, status: 500))

    #expect(await picture.save(replace(square)) == nil)

    #expect(picture.edit == nil)
    #expect(picture.shown == replace(square))
    #expect(picture.hasPicture)
    #expect(!picture.canAdjust)

    server.succeed("GET user")
    try await session.reloadAccount()
    #expect(picture.shown == nil)
    #expect(picture.storedSha == "uploaded-avatar")
  }

  @Test func theSentPictureShowsUntilTheNewVersionsBytesAreToHandNeverThePreviousOnes()
    async throws
  {
    let server = try SettingsServer()
    let session = try await loaded(server)
    let picture = PictureFieldModel(kind: .avatar, session: session)
    await picture.loadStored()
    let previous = try #require(picture.storedData)

    #expect(await picture.save(replace(square)) == nil)

    #expect(picture.storedSha == "uploaded-avatar")
    #expect(picture.storedData == nil)
    #expect(picture.sent == replace(square))
    #expect(!picture.showsStored)
    await picture.loadStored()
    #expect(picture.storedData == Data("uploaded-avatar".utf8))
    #expect(picture.storedData != previous)
    #expect(picture.sent == nil)
    #expect(picture.showsStored)
  }

  @Test func deleteIsSentAtOnceAndARefusalLeavesThePicture() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    let picture = PictureFieldModel(kind: .avatar, session: session)
    #expect(picture.hasPicture)

    server.fail("DELETE user/avatar", with: .json(#"{"detail":"Down"}"#, status: 500))
    #expect(await picture.save(.remove) == "Your profile picture was not deleted. Down")
    #expect(picture.edit == nil)
    #expect(picture.hasPicture)

    server.succeed("DELETE user/avatar")
    let before = server.requests.count
    #expect(await picture.save(.remove) == nil)
    #expect(sent(server, after: before) == ["DELETE user/avatar", "GET user"])
    #expect(session.user?.avatarSha256 == nil)
    #expect(!picture.hasPicture)
    #expect(!picture.canAdjust)
  }

  // MARK: - Adjust, copy, remove

  @Test func adjustReCropsTheOriginalWithNoUpload() async throws {
    let server = try SettingsServer()
    server.set("avatar_original_sha256", "avatar-original")
    server.set("avatar_crop", ["x": 0, "y": 0, "width": 10, "height": 10])
    let session = try await loaded(server)
    let picture = PictureFieldModel(kind: .avatar, session: session)
    #expect(picture.canAdjust)

    guard case .success(.bytes(let data, let purpose, let initial)) = await picture.open(.adjust)
    else {
      Issue.record("no original")
      return
    }
    #expect(data == Data("avatar-original".utf8))
    #expect(purpose == .adjust)
    #expect(initial == PictureCrop(x: 0, y: 0, width: 10, height: 10))
    #expect(body(server, "GET user/avatar/original")?.url?.query == "v=avatar-original")

    let source = PictureSource(data: data, width: 4032, height: 3024)
    picture.set(
      PictureCropping(purpose: purpose, source: source, initial: initial)
        .edit(cropping: CropFrame.Area(x: 500, y: 0, width: 3024, height: 3024), kind: .avatar))
    #expect(picture.caption == "Re-cropped when you save.")
    let before = server.requests.count
    #expect(await picture.send() == nil)

    #expect(sent(server, after: before) == ["PATCH user/avatar", "GET user"])
    #expect(
      body(server, "PATCH user/avatar")?.json
        == (try json(#"{"crop":{"x":500,"y":0,"width":3024,"height":3024}}"#)))
    #expect(session.user?.avatarSha256 == "adjusted-avatar")
  }

  @Test func adjustingAPictureWithNoOriginalReCropsWhatItShowsAsAReplacement() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    let picture = PictureFieldModel(kind: .avatar, session: session)

    guard case .success(.rendition(let data)) = await picture.open(.adjust) else {
      Issue.record("no rendition")
      return
    }
    #expect(data == Data(try #require(session.user?.avatarSha256).utf8))
  }

  @Test func adjustingAPendingPictureFetchesNothing() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    let picture = PictureFieldModel(kind: .avatar, session: session)
    picture.set(replace(square))
    let before = server.requests.count

    guard case .success(.cropping(let cropping)) = await picture.open(.adjust) else {
      Issue.record("no cropping")
      return
    }
    #expect(cropping.purpose == .replace(filename: "avatar.jpg", type: .jpeg))
    #expect(cropping.source == photo)
    #expect(cropping.initial == square)
    #expect(server.requests.count == before)
  }

  @Test func useProfilePictureIsOfferedOnlyWhereItHasAnOriginal() async throws {
    let server = try SettingsServer()
    var session = try await loaded(server)
    #expect(!PictureFieldModel(kind: .portrait, session: session).canCopy)
    #expect(!PictureFieldModel(kind: .avatar, session: session).canCopy)

    server.set("avatar_original_sha256", "avatar-original")
    session = try await loaded(server)
    let portrait = PictureFieldModel(kind: .portrait, session: session)
    #expect(portrait.canCopy)

    guard case .success(.bytes(let data, .copy, nil)) = await portrait.open(.copy) else {
      Issue.record("no original")
      return
    }
    #expect(data == Data("avatar-original".utf8))
    portrait.set(.copy(PictureSource(data: data, width: 3024, height: 4032), crop: portraitCrop))
    #expect(portrait.caption == "Your profile picture replaces your portrait when you save.")
    let before = server.requests.count
    #expect(await portrait.send() == nil)

    #expect(sent(server, after: before) == ["POST user/portrait/from-avatar", "GET user"])
    #expect(
      body(server, "POST user/portrait/from-avatar")?.json
        == (try json(#"{"crop":{"x":0,"y":72,"width":3024,"height":3888}}"#)))
    #expect(session.user?.portraitSha256 == "copied-portrait")
  }

  @Test func removeTakesThePictureOffAndOneAlreadyGoneCountsAsRemoved() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    let picture = PictureFieldModel(kind: .avatar, session: session)
    #expect(picture.bin == .remove)
    picture.pressBin()
    #expect(picture.edit == .remove)
    #expect(picture.bin == .keep)
    #expect(picture.caption == "Removed when you save.")
    #expect(!picture.canAdjust)
    #expect(picture.primaryLabel == "Upload")

    #expect(await picture.send() == nil)
    #expect(body(server, "DELETE user/avatar") != nil)
    #expect(session.user?.avatarSha256 == nil)
    #expect(picture.bin == nil)

    picture.set(.remove)
    #expect(await picture.send() == nil)
    #expect(picture.edit == nil)
  }

  @Test func aRemovalReadBackLeavesNothingSentAndUseProfilePictureComesBack() async throws {
    let server = try SettingsServer()
    server.set("avatar_original_sha256", "avatar-original")
    let session = try await loaded(server)
    let portrait = PictureFieldModel(kind: .portrait, session: session)
    #expect(portrait.canCopy)

    portrait.set(.remove)
    #expect(await portrait.send() == nil)

    #expect(session.user?.portraitSha256 == nil)
    #expect(portrait.sent == nil)
    #expect(portrait.canCopy)
  }

  @Test func anEditTheServerAnswersWithTheSameAccountLeavesNothingSent() async throws {
    let server = try SettingsServer()
    server.set("avatar_original_sha256", "avatar-original")
    // The account already holds what the adjust writes, as an unmoved crop leaves it.
    server.set("avatar_sha256", "adjusted-avatar")
    server.set("avatar_crop", ["x": 0, "y": 504, "width": 3024, "height": 3024])
    let session = try await loaded(server)
    let picture = PictureFieldModel(kind: .avatar, session: session)
    await picture.loadStored()
    let before = session.user

    #expect(await picture.save(.adjust(photo, crop: square)) == nil)
    #expect(session.user == before)

    #expect(picture.sent == nil)
    #expect(picture.canAdjust)
  }

  @Test func aPictureChangedElsewhereAfterASaveIsNotStoodInForByTheSavedOne() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    let picture = PictureFieldModel(kind: .avatar, session: session)
    #expect(await picture.save(replace(square)) == nil)
    await picture.loadStored()
    #expect(picture.sent == nil)

    server.set("avatar_sha256", "changed-on-the-web")
    try await session.reloadAccount()

    #expect(picture.storedData == nil)
    #expect(picture.sent == nil)
  }

  @Test func theSlotSaysWhatSavingWillDo() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    let picture = PictureFieldModel(kind: .avatar, session: session)
    #expect(picture.caption == PictureKind.avatar.help)
    #expect(picture.primaryLabel == "Replace")
    #expect(picture.showsStored)

    picture.set(replace(square))
    #expect(picture.caption == "Replaces your profile picture when you save.")
    #expect(picture.bin == .discard)
    #expect(picture.bin?.label(.avatar) == "Discard the new profile picture")
    picture.pressBin()
    #expect(picture.edit == nil)
    #expect(picture.showsStored)

    server.set("portrait_sha256", NSNull())
    let portrait = PictureFieldModel(kind: .portrait, session: try await loaded(server))
    #expect(portrait.primaryLabel == "Upload")
    #expect(portrait.bin == nil)
    #expect(!portrait.canAdjust)
    portrait.set(.replace(photo, filename: "portrait.jpg", type: .jpeg, crop: portraitCrop))
    #expect(portrait.caption == "Added when you save.")
  }

  // MARK: - Check-in

  @Test func thePortraitIsSentAfterTheFieldsAndReachesTheKeptSheet() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    let store = CheckinSheetStore(
      store: session.store, origin: origin, account: try #require(session.user).uuid)
    let old = CheckinSheetFile(
      name: "portrait", version: "old", etag: "\"old\"", contentType: "image/webp")
    let kept = CheckinSheet(
      name: "Test Diver", depthUnits: .metric, details: try server.checkinDetails(), totalDives: 3,
      maxDepth: 30, lastDiveStart: nil, portrait: old,
      cards: [
        CheckinSheetCard(
          certification: try KitFixture.decode(CertificationRead.self, "certification-front-only"),
          diveCenterName: nil, instructorName: nil,
          front: CheckinSheetFile(
            name: "side-1", version: "side-1", etag: nil, contentType: "image/jpeg"),
          back: nil)
      ],
      updatedAt: Date(timeIntervalSince1970: 1_800_000_000))
    let staging = try store.beginStaging()
    try staging.write(Data("old portrait".utf8), name: "portrait")
    try staging.write(Data("a card".utf8), name: "side-1")
    try store.commit(kept)

    let model = CheckinDetailsModel(session: session)
    await model.load()
    model.draft.phone = "+1 555 0100"
    model.portrait.set(.replace(photo, filename: "portrait.jpg", type: .jpeg, crop: portraitCrop))
    let before = server.requests.count
    #expect(await model.save(today: today))

    #expect(
      sent(server, after: before) == [
        "PATCH user/checkin-details", "PUT user/portrait", "GET user", "GET user/portrait",
      ])
    #expect(model.saveFailure == nil)
    let sheet = try #require(store.load())
    #expect(sheet.portrait?.version == "uploaded-portrait")
    #expect(store.data(for: try #require(sheet.portrait)) == Data("uploaded-portrait".utf8))
    #expect(sheet.details.phone == "+1 555 0100")
    #expect(sheet.updatedAt == kept.updatedAt)
    #expect(sheet.cards == kept.cards)
    #expect(store.data(for: try #require(sheet.cards.first?.front)) == Data("a card".utf8))
  }

  @Test func aRemovedPortraitLeavesTheKeptSheet() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    let store = CheckinSheetStore(
      store: session.store, origin: origin, account: try #require(session.user).uuid)
    let version = try #require(session.user?.portraitSha256)
    let staging = try store.beginStaging()
    try staging.write(Data("portrait".utf8), name: "portrait")
    try store.commit(
      CheckinSheet(
        name: "Test Diver", depthUnits: .metric, details: try server.checkinDetails(),
        totalDives: 3,
        maxDepth: 30, lastDiveStart: nil,
        portrait: CheckinSheetFile(
          name: "portrait", version: version, etag: nil, contentType: "image/webp"),
        cards: [], updatedAt: Date(timeIntervalSince1970: 1_800_000_000)))

    let model = CheckinDetailsModel(session: session)
    await model.load()
    model.portrait.pressBin()
    #expect(await model.save(today: today))

    #expect(body(server, "DELETE user/portrait") != nil)
    #expect(try #require(store.load()).portrait == nil)
    #expect(!store.hasFile("portrait"))
  }

  @Test func aRefusedPortraitLeavesTheDetailsSavedAndSaysExactlyThat() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    server.fail("PUT user/portrait", with: .json(#"{"detail":"Unsupported image."}"#, status: 415))
    let model = CheckinDetailsModel(session: session)
    await model.load()
    model.draft.phone = "+1 555 0100"
    model.portrait.set(.replace(photo, filename: "portrait.jpg", type: .jpeg, crop: portraitCrop))

    #expect(await !model.save(today: today))

    #expect(model.saveFailure == "Saved, but your portrait did not. Unsupported image.")
    #expect(model.details?.phone == "+1 555 0100")
    #expect(try server.checkinDetails().phone == "+1 555 0100")
    #expect(model.portrait.edit != nil)

    // The next save has only the portrait left to send.
    server.succeed("PUT user/portrait")
    let before = server.requests.count
    #expect(await model.save(today: today))
    #expect(sent(server, after: before).first == "PUT user/portrait")
    #expect(!sent(server, after: before).contains("PATCH user/checkin-details"))
    #expect(model.saveFailure == nil)
  }

  @Test func aPortraitAloneSendsNoDetails() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    let model = CheckinDetailsModel(session: session)
    await model.load()
    model.portrait.set(.replace(photo, filename: "portrait.jpg", type: .jpeg, crop: portraitCrop))
    let before = server.requests.count

    #expect(await model.save(today: today))

    #expect(sent(server, after: before).first == "PUT user/portrait")
    #expect(!sent(server, after: before).contains("PATCH user/checkin-details"))
    #expect(model.portrait.edit == nil)
  }

  @Test func theStoredPortraitIsTheKeptSheetsWhereItHoldsThatVersion() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    let version = try #require(session.user?.portraitSha256)
    let store = CheckinSheetStore(
      store: session.store, origin: origin, account: try #require(session.user).uuid)
    let staging = try store.beginStaging()
    try staging.write(Data("kept portrait".utf8), name: "portrait")
    try store.commit(
      CheckinSheet(
        name: "Test Diver", depthUnits: .metric, details: try server.checkinDetails(),
        totalDives: 3,
        maxDepth: 30, lastDiveStart: nil,
        portrait: CheckinSheetFile(
          name: "portrait", version: version, etag: nil, contentType: "image/webp"),
        cards: [], updatedAt: Date()))
    let picture = PictureFieldModel(kind: .portrait, session: session)
    let before = server.requests.count

    await picture.loadStored()

    #expect(picture.storedData == Data("kept portrait".utf8))
    #expect(server.requests.count == before)
  }
}
