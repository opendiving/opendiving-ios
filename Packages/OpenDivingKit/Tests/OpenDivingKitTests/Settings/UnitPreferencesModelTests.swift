import Foundation
import OpenDivingKit
import Testing

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// The units sheet a long press on a unit toggle opens, and the toggles every form open shares.
@MainActor
struct UnitPreferencesModelTests {
  private let origin = ClientHarness.origin
  private let root = FileManager.default.temporaryDirectory
    .appendingPathComponent("UnitPreferencesModelTests-\(UUID().uuidString)", isDirectory: true)

  private func session(
    _ server: SettingsServer, connectivity: SettingsConnectivity = SettingsConnectivity()
  ) -> Session {
    Session(
      transport: server, secrets: InMemorySecretStore([origin.description: "refresh-0"]),
      activeOrigin: InMemoryActiveOriginStore(origin), background: NoBackgroundExecution(),
      connectivity: connectivity, applicationSupport: root, userAgent: ClientHarness.userAgent)
  }

  private func loaded(_ server: SettingsServer) async throws -> Session {
    let session = session(server)
    try await session.loadAccount()
    return session
  }

  private func writes(_ server: SettingsServer) -> [URLRequest] {
    server.requests.filter { $0.httpMethod == "PATCH" }
  }

  private func stored(_ session: Session) throws -> EntryUnits {
    let account = try #require(session.user?.uuid)
    return EntryUnitsStore(store: session.store, origin: origin, account: account).load()
  }

  @Test func aToggleFlippedInOneFormShowsInEveryFormOpen() async throws {
    let session = try await loaded(SettingsServer())
    let form = DiveFormModel(session: session, mode: .create)
    let sheet = RecordEntryUnits(session: session)

    sheet.toggle(.depth)
    form.toggleEntryUnits(.pressure)

    #expect(form.entryUnits(.depth) == .imperial)
    #expect(form.entryUnits(.altitude) == .imperial)
    #expect(sheet.units(.pressure) == .imperial)
    #expect(sheet.units(.temperature) == .metric)
  }

  @Test func aFormOpeningReadsWhatThePhoneKeepsAgain() async throws {
    let session = try await loaded(SettingsServer())
    let form = DiveFormModel(session: session, mode: .create)
    form.toggleEntryUnits(.weight)
    // Written outside this process's forms, as a forget and a sign-in again leave it.
    let account = try #require(session.user?.uuid)
    try EntryUnitsStore(store: session.store, origin: origin, account: account)
      .save(EntryUnits())

    let sheet = RecordEntryUnits(session: session)

    #expect(sheet.units(.weight) == .metric)
    #expect(form.entryUnits(.weight) == .metric)
  }

  @Test func aQuickChoiceSendsEveryFamilyAndSwitchesEveryToggleToIt() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    let form = DiveFormModel(session: session, mode: .create)
    let sheet = RecordEntryUnits(session: session)
    form.toggleEntryUnits(.temperature)
    let model = UnitPreferencesModel(session: session)
    #expect(model.units == .metric)

    model.chooseAll(.imperial)
    #expect(await model.save())

    let allImperial =
      #"{"unit_preferences":{"depth":"imperial","pressure":"imperial","volume":"imperial","#
      + #""weight":"imperial","temperature":"imperial"}}"#
    #expect(writes(server).first?.json == (try JSONValue.parse(Data(allImperial.utf8))))
    #expect(session.units == .imperial)
    #expect(form.units == .imperial)
    #expect(sheet.account == .imperial)
    for measure in Measure.entryDimensions {
      #expect(form.entryUnits(measure) == .imperial)
      #expect(sheet.units(measure) == .imperial)
    }
    #expect(try stored(session) == EntryUnits())
  }

  @Test func aFamilyChangedIsSentAloneAndItsTogglesFollowIt() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    let form = DiveFormModel(session: session, mode: .create)
    form.toggleEntryUnits(.depth)
    let model = UnitPreferencesModel(session: session)

    model.units[.pressure] = .imperial
    #expect(await model.save())

    #expect(
      writes(server).first?.json
        == (try JSONValue.parse(Data(#"{"unit_preferences":{"pressure":"imperial"}}"#.utf8))))
    #expect(session.units == UnitPreferences.metric.merging([.pressure: .imperial]))
    #expect(form.entryUnits(.pressure) == .imperial)
    #expect(form.entryUnits(.depth) == .metric)
    #expect(form.entryUnits(.weight) == .metric)
  }

  @Test func savingTheAccountsOwnUnitsSendsNothingAndSwitchesTheTogglesBack() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    let form = DiveFormModel(session: session, mode: .create)
    form.toggleEntryUnits(.depth)
    form.toggleEntryUnits(.pressure)
    let model = UnitPreferencesModel(session: session)
    #expect(model.hasChanges)

    #expect(await model.save())

    #expect(writes(server).isEmpty)
    #expect(form.entryUnits(.depth) == .metric)
    #expect(form.entryUnits(.pressure) == .metric)
    #expect(try stored(session) == EntryUnits())
    #expect(!model.hasChanges)
  }

  @Test func withEveryBoxInTheChosenUnitsThereIsNothingToSave() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    let model = UnitPreferencesModel(session: session)
    #expect(!model.hasChanges)
    model.units[.weight] = .imperial
    #expect(model.hasChanges)

    // Pounds kept on this phone, then chosen for the account on the web.
    DiveFormModel(session: session, mode: .create).toggleEntryUnits(.weight)
    server.set(
      "unit_preferences",
      [
        "depth": "metric", "pressure": "metric", "volume": "metric", "weight": "imperial",
        "temperature": "metric",
      ])
    try await session.reloadAccount()

    #expect(!UnitPreferencesModel(session: session).hasChanges)
  }

  @Test func unitsTakenButNotReadBackAreWhatEveryFormTypesInUntilTheNextRead() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    server.fail("GET user", with: .json(#"{"detail":"Busy"}"#, status: 503))
    let form = DiveFormModel(session: session, mode: .create)
    form.toggleEntryUnits(.depth)
    let model = UnitPreferencesModel(session: session)

    model.chooseAll(.imperial)
    #expect(await model.save())

    #expect(session.units == .metric)
    #expect(form.units == .imperial)
    for measure in Measure.entryDimensions {
      #expect(form.entryUnits(measure) == .imperial)
    }
    #expect(RecordEntryUnits(session: session).units(.temperature) == .imperial)
    let again = UnitPreferencesModel(session: session)
    #expect(again.units == .imperial)
    #expect(!again.hasChanges)

    // The next read is the account, whatever the web did to it meanwhile.
    server.succeed("GET user")
    server.setUnits(.metric)
    try await session.reloadAccount()
    #expect(form.units == .metric)
    #expect(form.entryUnits(.depth) == .metric)
  }

  @Test func aWriteThatSavesNothingKeepsTheTogglesAndSaysWhy() async throws {
    let server = try SettingsServer()
    let session = try await loaded(server)
    server.fail("PATCH user", with: .json(#"{"detail":"Something broke"}"#, status: 500))
    let form = DiveFormModel(session: session, mode: .create)
    form.toggleEntryUnits(.depth)
    let model = UnitPreferencesModel(session: session)

    model.chooseAll(.imperial)
    #expect(await model.save() == false)

    #expect(model.write.failure == "Something broke")
    #expect(session.units == .metric)
    #expect(form.entryUnits(.depth) == .imperial)
    #expect(form.entryUnits(.temperature) == .metric)
    #expect(
      try stored(session).overrides == [
        "depth": .imperial, "visibility": .imperial, "altitude": .imperial,
      ])
  }

  @Test func withNoRouteTheUnitsAreNotSavedButTheTogglesStillSwitchBack() async throws {
    let server = try SettingsServer()
    let connectivity = SettingsConnectivity()
    let session = session(server, connectivity: connectivity)
    try await session.loadAccount()
    connectivity.isRouteAvailable = false
    let form = DiveFormModel(session: session, mode: .create)
    form.toggleEntryUnits(.weight)
    let model = UnitPreferencesModel(session: session)

    model.chooseAll(.imperial)
    #expect(await model.save() == false)
    #expect(model.write.failure == APIError.noRoute.message)
    #expect(form.entryUnits(.weight) == .imperial)

    model.chooseAll(.metric)
    #expect(await model.save())
    #expect(writes(server).isEmpty)
    #expect(form.entryUnits(.weight) == .metric)
  }

  @Test func signedOutTheFormsAndTheSheetReadTheUnitsThePhoneKept() async throws {
    let server = try SettingsServer()
    server.setUnits(.imperial)
    let session = try await loaded(server)
    try await session.signOut()
    #expect(session.units == .metric)

    #expect(RecordEntryUnits(session: session).units(.depth) == .imperial)
    #expect(DiveFormModel(session: session, mode: .create).entryUnits(.depth) == .imperial)
    #expect(UnitPreferencesModel(session: session).units == .imperial)
  }
}
