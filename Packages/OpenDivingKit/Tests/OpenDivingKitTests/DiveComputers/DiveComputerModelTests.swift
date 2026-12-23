import Foundation
import Testing

@testable import OpenDivingKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// The screen's model over the engine and a fake link that replays scripted downloads into a
/// temporary account directory, with the server stubbed and no route: what the phone keeps to
/// import, what the account remembers, and what each state says.
@MainActor
struct DiveComputerModelTests {
  private typealias F = DiveComputerFixtures

  private let root = FileManager.default.temporaryDirectory
    .appendingPathComponent("DiveComputerModelTests-\(UUID().uuidString)", isDirectory: true)
  private let log = EventLog()

  /// A session signed in, with the account loaded unless `loaded` is false, and no route unless
  /// `routed`.
  private func session(_ server: ImportServer, loaded: Bool = true, routed: Bool = false)
    async throws -> Session
  {
    let route = SwitchedRoute()
    route.isRouteAvailable = routed
    let session = Session(
      transport: server,
      secrets: InMemorySecretStore([ImportServer.origin.description: "refresh"]),
      activeOrigin: InMemoryActiveOriginStore(ImportServer.origin),
      background: LoggingBackgroundExecution(log: log), connectivity: route,
      applicationSupport: root, userAgent: ClientHarness.userAgent, accessToken: "live")
    if loaded { try await session.loadAccount() }
    return session
  }

  /// With `waits`, a wait for the server never ends before its answer.
  private func engine(
    _ session: Session, _ link: FakeDiveComputerLink = FakeDiveComputerLink(),
    now: Date = DiveComputerFixtures.moment, clock: MovingClock? = nil,
    watch: DiveComputerWatch? = nil, waits: Bool = false
  ) -> DiveComputerEngine {
    let time: @Sendable () -> Date
    if let clock { time = { clock.now } } else { time = { now } }
    let sleep: @Sendable (Date) async throws -> Void
    if waits {
      sleep = { _ in try await Task.sleep(for: .seconds(24 * 60 * 60)) }
    } else {
      sleep = { try await Task.sleep(for: .seconds(max(0, $0.timeIntervalSinceNow))) }
    }
    let engine = DiveComputerEngine(
      session: session, makeLink: { link }, generator: F.generator, watch: watch,
      workFolder: root.appendingPathComponent("Work", isDirectory: true), now: time,
      zone: F.helsinki, sleep: sleep)
    engine.accountLoaded()
    return engine
  }

  private func model(
    _ session: Session, _ link: FakeDiveComputerLink, now: Date = DiveComputerFixtures.moment,
    clock: MovingClock? = nil, watch: DiveComputerWatch? = nil, waits: Bool = false
  ) -> DiveComputerModel {
    DiveComputerModel(
      engine: engine(session, link, now: now, clock: clock, watch: watch, waits: waits),
      zone: F.helsinki)
  }

  /// The archives kept to import for `account`, oldest first.
  private func archives(_ session: Session, _ account: UUID = ImportServer.accountA)
    -> [DownloadArchive]
  {
    DownloadStore(store: session.store, origin: ImportServer.origin, account: account).archives()
  }

  private func scanned(_ model: DiveComputerModel) async throws -> DiveComputerModel.Row {
    model.pair()
    await model.watch()
    for _ in 0..<1000 where model.rows.isEmpty { await Task.yield() }
    return try #require(model.rows.first)
  }

  private func download(_ model: DiveComputerModel) async throws {
    model.connect(try await scanned(model))
    await model.settled()
  }

  private func computers(_ session: Session, _ account: UUID = ImportServer.accountA)
    -> DiveComputerStore
  {
    DiveComputerStore(store: session.store, origin: ImportServer.origin, account: account)
  }

  @Test func aCompletedDownloadIsOneArchiveOnThePhoneAndAdvancesTheRecord() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    link.scripts = [FakeDiveComputerLink.script(F.perdix, F.perdixDownload)]
    let model = model(session, link)

    let row = try await scanned(model)
    #expect(row.title == "Shearwater Perdix 3")
    #expect(row.subtitle == nil)
    #expect(model.paired.isEmpty)
    #expect(model.unpairedRows == [row])
    model.connect(row)
    await model.settled()

    #expect(model.phase == .finished)
    #expect(model.outcome?.kind == .kept)
    #expect(model.outcome?.sentence == "2 dives downloaded. 1 dive could not be read.")
    let archive = try #require(archives(session).first)
    #expect(archives(session).count == 1)
    #expect(archive.filename == "shearwater-perdix-3_D9772626_2026-10-25T0920.zip")
    #expect(archive.summary.dives == 2)
    #expect(archive.refusal == nil)
    #expect(!archive.receivedBeforeAccountKnown)

    let record = try #require(
      computers(session).record(family: .shearwaterPetrel, serial: "d9772626"))
    #expect(record.fingerprint == F.fingerprint(3))
    #expect(record.lastDownloaded == F.moment)
    #expect(record.peripheral == F.perdixFound.id)
    #expect(!record.receivedBeforeAccountKnown)
    #expect(log.all == ["begin", "end"])
    #expect(link.fingerprintsSet == [nil])

    // The row now carries what the phone remembers.
    model.startScanning()
    for _ in 0..<1000 where model.rows.first?.subtitle == nil { await Task.yield() }
    #expect(model.rows.first?.subtitle == "Serial D9772626 · Last downloaded 25 October")
    // It is paired now: listed among the paired computers, connectable while seen, and no
    // longer among the others found.
    let paired = try #require(model.paired.first)
    #expect(model.paired.count == 1)
    #expect(paired.title == "Shearwater Perdix 3")
    // No route here: the archive waits.
    #expect(model.status(paired.record) == "2 dives waiting to upload")
    #expect(paired.row?.computer == F.perdixFound)
    #expect(model.unpairedRows.isEmpty)
  }

  /// The watch over this test's phone, launched and Bluetooth on.
  private func watch(_ watcher: FakeDiveComputerWatcher) -> DiveComputerWatch {
    let root = root
    let watch = DiveComputerWatch(
      log: DiveComputerWatchLog(file: root.appendingPathComponent("dive-computer-watch.log")),
      pairings: { DiveComputerStore.pairings(applicationSupport: root) },
      makeWatcher: { watcher }, now: { F.moment })
    watch.launched()
    watcher.send(.state(.on, detail: "poweredOn"))
    return watch
  }

  @Test func aDownloadFromTheScreenWithdrawsTheWatchsRequestUntilItEnds() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    link.scripts = [FakeDiveComputerLink.script(F.perdix, F.perdixDownload)]
    let watcher = FakeDiveComputerWatcher()
    try computers(session).save(
      DiveComputerRecord(identity: F.perdix, peripheral: F.perdixFound.id))
    let watch = watch(watcher)
    #expect(watcher.take() == [.start, .arm(F.perdixFound.id, after: 0)])

    let model = model(session, link, watch: watch)
    let row = try await scanned(model)
    _ = watcher.take()
    link.holdBeforeEnd = true
    model.connect(row)
    #expect(watcher.take() == [.observe(false), .disarm(F.perdixFound.id)])
    await link.untilHeld()
    #expect(watcher.take().isEmpty)
    link.release()
    await model.settled()
    #expect(watcher.take() == [.arm(F.perdixFound.id, after: DiveComputerWatch.revisitDelay)])
  }

  @Test func aScanMovesAPairedComputersHintAndTheWatchsRequestWithIt() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    let watcher = FakeDiveComputerWatcher()
    let before = UUID()
    var record = DiveComputerRecord(
      identity: F.ocean, peripheral: before, fingerprint: F.fingerprint(1))
    try computers(session).save(record)
    let watch = watch(watcher)
    #expect(watcher.take() == [.start, .arm(before, after: 0)])

    let model = model(session, link, watch: watch)
    let row = try await scanned(model)
    #expect(row.recordID == record.id)
    record.peripheral = F.oceanFound.id
    #expect(computers(session).record(family: .suuntoNautic, serial: F.ocean.serial) == record)
    #expect(watcher.take().contains(.arm(F.oceanFound.id, after: 0)))
    #expect(!watcher.calls.contains(.arm(before, after: 0)))
  }

  @Test func nothingNewOffersChoosingWhichSetsTheFingerprintAside() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    link.scripts = [
      FakeDiveComputerLink.script(F.perdix, F.perdixDownload),
      FakeDiveComputerLink.script(F.perdix, []),
      FakeDiveComputerLink.script(F.perdix, Array(F.perdixDownload.prefix(1))),
    ]
    let model = model(session, link)
    try await download(model)
    try await download(model)

    #expect(link.fingerprintsSet == [nil, F.fingerprint(3)])
    #expect(model.outcome?.kind == .nothingNew)
    #expect(model.outcome?.sentence == "No new dives since 25 October.")
    #expect(model.outcome?.offersChoosing == true)

    model.chooseDives()
    await model.settled()
    #expect(link.fingerprintsSet == [nil, F.fingerprint(3), nil])
    #expect(model.outcome?.kind == .kept)
    // Each walk is an archive of its own.
    #expect(archives(session).map(\.summary.dives).sorted() == [1, 2])
  }

  @Test func aComputerThatListsNoDiveSaysSo() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    link.scripts = [FakeDiveComputerLink.script(F.perdix, [])]
    let model = model(session, link)
    try await download(model)
    #expect(model.outcome?.kind == .noDives)
    #expect(model.outcome?.sentence == "No dives on this computer.")
  }

  @Test func anEmptyReadOrACancelHandsTheDivesOverAndLeavesTheFingerprint() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    link.scripts = [
      FakeDiveComputerLink.script(F.perdix, F.perdixDownload, end: .init(.complete, emptyReads: 1))
    ]
    let model = model(session, link)
    try await download(model)
    #expect(model.outcome?.kind == .kept)
    #expect(archives(session).count == 1)
    let record = try #require(
      computers(session).record(family: .shearwaterPetrel, serial: "D9772626"))
    #expect(record.fingerprint == nil)
    #expect(record.lastDownloaded == nil)

    link.holdBeforeEnd = true
    link.scripts = [FakeDiveComputerLink.script(F.perdix, Array(F.perdixDownload.prefix(2)))]
    model.connect(try #require(model.rows.first))
    await link.untilHeld()
    await until { model.divesDownloaded == 2 }
    #expect(model.phase == .downloading)
    #expect(model.downloadingText == "Downloading dive 3")
    #expect(model.progress == 0.25)
    model.cancel()
    link.release()
    await model.settled()
    #expect(model.outcome?.sentence == "The download was cancelled. 2 dives downloaded.")
    #expect(
      computers(session).record(family: .shearwaterPetrel, serial: "D9772626")?.fingerprint == nil)
  }

  /// A watch's run is no dive, but the walk met it: the fingerprint moves past it as past a dive,
  /// or every later download would meet it again.
  @Test func anEntrySkippedAsNoDiveAdvancesTheFingerprintPastIt() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    link.scripts = [
      [.identified(F.ocean), .watchZone(F.helsinki), .skipped(fingerprint: F.fingerprint(0x13))]
        + F.oceanDownload.map { .dive($0) } + [.finished(.init(.complete))],
      [
        .identified(F.ocean), .skipped(fingerprint: F.fingerprint(0x14)),
        .finished(.init(.complete)),
      ],
      [.identified(F.ocean), .finished(.init(.complete))],
    ]
    let model = model(session, link)
    try await download(model)
    #expect(model.outcome?.sentence == "2 dives downloaded.")
    #expect(archives(session).first?.summary.dives == 2)
    let ocean = { computers(session).record(family: .suuntoNautic, serial: "253810000400") }
    #expect(ocean()?.fingerprint == F.fingerprint(0x13))

    // A walk that met only skipped entries keeps no archive and still advances.
    try await download(model)
    #expect(model.outcome?.kind == .nothingNew)
    #expect(model.outcome?.sentence == "No new dives since 25 October.")
    #expect(archives(session).count == 1)
    #expect(ocean()?.fingerprint == F.fingerprint(0x14))
    #expect(ocean()?.lastDownloaded == F.moment)

    try await download(model)
    #expect(link.fingerprintsSet == [nil, F.fingerprint(0x13), F.fingerprint(0x14)])
  }

  @Test func aSkipOnlyWalkThatMetAnEmptyReadLeavesTheFingerprint() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    link.scripts = [
      [
        .identified(F.ocean), .skipped(fingerprint: F.fingerprint(0x14)),
        .finished(.init(.complete, emptyReads: 1)),
      ]
    ]
    let model = model(session, link)
    try await download(model)
    #expect(model.outcome?.kind == .noDives)
    // Paired at the connection, its fingerprint unmoved.
    let record = computers(session).record(family: .suuntoNautic, serial: "253810000400")
    #expect(record != nil)
    #expect(record?.fingerprint == nil)
  }

  @Test func aNauticWalkThatFailsBeforeAnyDiveSaysWhereItStopped() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    link.scripts = [
      [.identified(F.ocean), .finished(.init(.failed(status: "DC_STATUS_PROTOCOL")))]
    ]
    let model = model(session, link)
    let row = try await scanned(model)
    #expect(row.title == "Suunto Ocean")
    #expect(row.subtitle == "Serial 253810000400")
    model.connect(row)
    await model.settled()
    #expect(model.outcome?.kind == .failed)
    #expect(model.outcome?.sentence == "The download stopped: DC_STATUS_PROTOCOL.")
  }

  @Test func aComputerThatDoesNotAnswerSaysToWakeIt() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    link.scripts = [[.finished(.init(.unreachable))]]
    let model = model(session, link)
    model.connect(try await scanned(model))
    await model.settled()
    #expect(model.outcome?.kind == .failed)
    #expect(
      model.outcome?.sentence
        == "The dive computer did not answer. Wake it and turn on its Bluetooth, then connect"
        + " again. If you forgot it in the Settings app's Bluetooth list, start a new pairing"
        + " from the dive computer's own Bluetooth menu first.")
  }

  /// A Perdix 3 forgotten in the Settings app advertises under a new identifier, and the old one
  /// reaches nothing.
  private static let perdixRepaired = FoundComputer(
    id: UUID(uuidString: "81ca6ae8-0bde-2b4b-64e4-36a550ab47c6")!, name: "Perdix 3",
    family: .shearwaterPetrel, vendor: "Shearwater", product: "Perdix 3", modelNumber: 14)

  @Test func aScanListsOnlyWhatItFinds() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    let model = model(session, link)
    _ = try await scanned(model)

    link.found = [F.oceanFound]
    model.stopScanning()
    model.startScanning()
    #expect(model.rows.isEmpty)
    await until { !model.rows.isEmpty }
    #expect(model.rows.map(\.computer) == [F.oceanFound])
  }

  @Test func comingBackToTheForegroundStartsTheScanOver() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    let model = model(session, link)
    _ = try await scanned(model)

    link.found = [Self.perdixRepaired]
    model.appBecameActive()
    await until { model.rows.first?.computer == Self.perdixRepaired }
    #expect(model.phase == .scanning)
    #expect(model.rows.map(\.computer) == [Self.perdixRepaired])
  }

  @Test func comingBackToTheForegroundKeepsAnOutcome() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    link.scripts = [[.finished(.init(.unreachable))]]
    let model = model(session, link)
    model.connect(try await scanned(model))
    await model.settled()

    model.appBecameActive()
    #expect(model.phase == .finished)
    #expect(model.outcome?.kind == .failed)
  }

  @Test func aSerialSeenUnderAnotherIdentifierReplacesItsRow() async throws {
    let session = try await session(try ImportServer())
    let moved = FoundComputer(
      id: UUID(), name: F.oceanFound.name, family: .suuntoNautic, vendor: "Suunto",
      product: "Ocean", modelNumber: 1)
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound, F.perdixFound, moved]
    let model = model(session, link)
    _ = try await scanned(model)
    await until { model.rows.count == 2 && model.rows.first?.computer == moved }
    #expect(model.rows.map(\.computer) == [moved, F.perdixFound])
  }

  @Test func instantsWithNoZoneAskAfterTheWalkOutsideTheBackgroundAssertion() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    link.scripts = [FakeDiveComputerLink.script(F.ocean, F.oceanDownload)]
    let model = model(session, link)
    model.connect(try await scanned(model))
    for _ in 0..<1000 where model.phase != .askingTimeZone { await Task.yield() }
    #expect(model.phase == .askingTimeZone)
    #expect(model.suggestedZone == F.helsinki)
    #expect(archives(session).isEmpty)
    #expect(log.all == ["begin", "end"])

    let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
    model.answerTimeZone(tokyo)
    await model.settled()
    #expect(log.all == ["begin", "end", "begin", "end"])
    let started = try startedAt(session, try #require(archives(session).first))
    #expect(started == ["2026-10-26T19:00:00+09:00", "2026-10-24T19:00:00+09:00"])
  }

  @Test func divesUnderADayOldTakeTheWatchsZoneWithNoQuestion() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    link.scripts = [FakeDiveComputerLink.script(F.ocean, F.oceanDownload, zone: F.helsinki)]
    let model = model(session, link)
    try await download(model)
    #expect(log.all == ["begin", "end"])
    #expect(
      try startedAt(session, try #require(archives(session).first)) == [
        "2026-10-26T12:00:00+02:00", "2026-10-24T13:00:00+03:00",
      ])
  }

  /// The watch shows where it is now, so a dive over a day old may have been somewhere else; the
  /// answer stands for its download alone, and the next recent dive takes the watch's zone again.
  @Test func anOlderDiveAsksOfferingTheWatchsZoneAndTheAnswerIsNotKept() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    let dubai = try #require(TimeZone(identifier: "Asia/Dubai"))
    let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
    link.scripts = [
      FakeDiveComputerLink.script(F.ocean, Array(F.oceanDownload.suffix(1)), zone: dubai)
    ]
    let older = model(session, link, now: F.moment.addingTimeInterval(4 * 24 * 60 * 60))
    older.connect(try await scanned(older))
    await until { older.phase == .askingTimeZone }
    #expect(older.phase == .askingTimeZone)
    #expect(older.suggestedZone == dubai)
    older.answerTimeZone(tokyo)
    await older.settled()
    #expect(
      try startedAt(session, try #require(archives(session).first)) == ["2026-10-24T19:00:00+09:00"]
    )

    let nextLink = FakeDiveComputerLink()
    nextLink.found = [F.oceanFound]
    nextLink.scripts = [
      FakeDiveComputerLink.script(F.ocean, Array(F.oceanDownload.prefix(1)), zone: dubai)
    ]
    let recent = model(session, nextLink)
    try await download(recent)
    #expect(recent.outcome?.kind == .kept)
    #expect(
      try startedAt(session, try #require(archives(session).first)).contains(
        "2026-10-26T14:00:00+04:00"))
  }

  /// `dive` with the head a Nautic's bytes open with: the wall clock under `hours`, then the
  /// offset in quarter hours.
  private func logged(_ dive: DownloadedDive, instant: TimeInterval, hours: Int) -> DownloadedDive {
    let clock = UInt64(Int(instant) + hours * 3600) * 1000
    let base = (0..<7).map { UInt8(clock >> (8 * UInt64($0)) & 0xFF) } + [UInt8(hours * 4)]
    return DownloadedDive(
      identity: dive.identity, fingerprint: dive.fingerprint,
      bytes: Data("SBEM0103".utf8) + [0x01, 0x08] + base, reading: dive.reading)
  }

  /// The offset is the one the dive was logged under, so its age and the watch's zone now say
  /// nothing about it.
  @Test func aLoggedOffsetAsksNothingHoweverOldAndBeatsTheWatch() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    let dubai = try #require(TimeZone(identifier: "Asia/Dubai"))
    let dives = [logged(F.oceanDownload[0], instant: 1_793_008_800, hours: 3)]
    link.scripts = [FakeDiveComputerLink.script(F.ocean, dives, zone: dubai)]
    let model = model(session, link, now: F.moment.addingTimeInterval(4 * 24 * 60 * 60))
    try await download(model)
    #expect(model.outcome?.kind == .kept)
    #expect(
      try startedAt(session, try #require(archives(session).first)) == ["2026-10-26T13:00:00+03:00"]
    )
  }

  @Test func theQuestionIsLeftOnlyTheDivesThatLoggedNoOffset() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
    let dives = [
      logged(F.oceanDownload[0], instant: 1_793_008_800, hours: 3), F.oceanDownload[1],
    ]
    link.scripts = [FakeDiveComputerLink.script(F.ocean, dives)]
    let model = model(session, link)
    model.connect(try await scanned(model))
    await until { model.phase == .askingTimeZone }
    #expect(model.phase == .askingTimeZone)
    model.answerTimeZone(tokyo)
    await model.settled()
    #expect(
      try startedAt(session, try #require(archives(session).first)) == [
        "2026-10-26T13:00:00+03:00", "2026-10-24T19:00:00+09:00",
      ])
  }

  @Test func noAccountToKeepTheDivesForStartsNothing() async throws {
    let server = try ImportServer()
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    let other = FileManager.default.temporaryDirectory
      .appendingPathComponent("DiveComputerModelTests-\(UUID().uuidString)", isDirectory: true)
    let fresh = Session(
      transport: server,
      secrets: InMemorySecretStore([ImportServer.origin.description: "refresh"]),
      activeOrigin: InMemoryActiveOriginStore(ImportServer.origin),
      background: NoBackgroundExecution(), applicationSupport: other,
      userAgent: ClientHarness.userAgent, accessToken: "live")
    let loading = model(fresh, link)
    loading.pair()
    await loading.watch()
    #expect(loading.blocker == DiveComputerText.accountLoading)
    #expect(link.downloads == 0)
  }

  @Test func aDownloadBeforeTheLoadIsMarkedAndALoadNamingAnotherAccountRemovesItsRecord()
    async throws
  {
    let server = try ImportServer()
    let first = try await session(server)
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    link.scripts = [FakeDiveComputerLink.script(F.perdix, F.perdixDownload)]
    try await download(model(first, link))

    // Signed in again, the account not yet loaded: kept for A, marked, beside A's own archive.
    let later = try await session(server, loaded: false)
    let engine = engine(later, link)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, Array(F.perdixDownload.prefix(1)))]
    let model = DiveComputerModel(engine: engine, zone: F.helsinki)
    try await download(model)
    #expect(archives(later).count == 2)
    #expect(Set(archives(later).map(\.receivedBeforeAccountKnown)) == [false, true])
    #expect(
      computers(later).record(family: .shearwaterPetrel, serial: "D9772626")?
        .receivedBeforeAccountKnown == true)

    server.signIn(as: ImportServer.accountB)
    try await later.loadAccount()
    engine.accountLoaded()
    #expect(
      computers(later).record(family: .shearwaterPetrel, serial: "D9772626")?.fingerprint == nil)
    #expect(computers(later, ImportServer.accountB).records().map(\.fingerprint) == [nil])
    #expect(archives(later).map(\.summary.dives) == [2])
    #expect(archives(later, ImportServer.accountB).map(\.summary.dives) == [1])
    #expect(engine.archives.map(\.summary.dives) == [1])
  }

  @Test func marksAreSettledOnlyAfterWholeRecordsBecomePairings() async throws {
    let session = try await session(try ImportServer())
    func folder(_ account: UUID) -> URL {
      session.store.directory(for: ImportServer.origin, account: account)
        .appendingPathComponent("DiveComputers", isDirectory: true)
    }
    try F.writeWholeRecord(
      DiveComputerRecord(
        identity: F.perdix, fingerprint: F.fingerprint(3), receivedBeforeAccountKnown: true),
      in: folder(ImportServer.accountA))
    try F.writeWholeRecord(
      DiveComputerRecord(
        identity: F.ocean, fingerprint: F.fingerprint(4), receivedBeforeAccountKnown: true),
      in: folder(ImportServer.accountB))

    _ = engine(session)

    let records = computers(session).records()
    #expect(records.map(\.family) == [.shearwaterPetrel, .suuntoNautic])
    #expect(records.first?.fingerprint == F.fingerprint(3))
    #expect(records.first?.receivedBeforeAccountKnown == false)
    #expect(computers(session, ImportServer.accountB).records().last?.fingerprint == nil)
  }

  @Test func aColdStartBeforeTheLoadKnowsTheComputerOfAWholeRecord() async throws {
    let session = try await session(try ImportServer(), loaded: false)
    try F.writeWholeRecord(
      DiveComputerRecord(identity: F.perdix, fingerprint: F.fingerprint(3)),
      in: session.store.directory(for: ImportServer.origin, account: ImportServer.accountA)
        .appendingPathComponent("DiveComputers", isDirectory: true))

    _ = DiveComputerEngine(
      session: session, makeLink: { FakeDiveComputerLink() }, generator: F.generator)

    #expect(
      computers(session).record(family: .shearwaterPetrel, serial: "D9772626")?.fingerprint
        == F.fingerprint(3))
  }

  @Test func aComputerPairedForOneAccountDownloadsEverythingForTheNext() async throws {
    let server = try ImportServer()
    let first = try await session(server)
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    link.scripts = [FakeDiveComputerLink.script(F.perdix, F.perdixDownload)]
    try await download(model(first, link))

    server.signIn(as: ImportServer.accountB)
    let next = try await session(server)
    let model = model(next, link)
    await model.watch()
    #expect(model.paired.map(\.title) == ["Shearwater Perdix 3"])
    // B has not said which of its dives to take: the list says so rather than *No dives yet*.
    #expect(
      model.paired.first.map { model.status($0.record) } == "Choose which dives to download")

    link.scripts = [FakeDiveComputerLink.script(F.perdix, F.perdixDownload)]
    try await download(model)
    #expect(link.fingerprintsSet == [nil, nil])
    #expect(model.outcome?.kind == .kept)
    #expect(
      computers(next, ImportServer.accountB).record(family: .shearwaterPetrel, serial: "D9772626")?
        .fingerprint == F.fingerprint(3))
  }

  @Test func aLoadDuringTheWalkNamingAnotherAccountMovesNoFingerprint() async throws {
    let server = try ImportServer()
    _ = try await session(server)
    let later = try await session(server, loaded: false)
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    link.holdBeforeEnd = true
    link.scripts = [FakeDiveComputerLink.script(F.perdix, F.perdixDownload)]
    let engine = engine(later, link)
    let model = DiveComputerModel(engine: engine, zone: F.helsinki)
    model.connect(try await scanned(model))
    await link.untilHeld()

    server.signIn(as: ImportServer.accountB)
    try await later.loadAccount()
    engine.accountLoaded()
    link.release()
    await model.settled()

    // Kept for A, marked, and moved to B by the upload that follows the walk.
    #expect(model.outcome?.kind == .kept)
    #expect(archives(later).isEmpty)
    #expect(archives(later, ImportServer.accountB).count == 1)
    #expect(computers(later).records().map(\.fingerprint) == [nil])
    #expect(computers(later, ImportServer.accountB).records().map(\.fingerprint) == [nil])
  }

  /// Waits until the fake holds, however busy the main actor is with other suites: by the hold
  /// itself, not a count of turns, after which a release would reach nothing and the hold stand.
  private func held(_ link: FakeDiveComputerLink) async {
    await link.untilHeld()
  }

  /// Waits until the model has taken in what the fake yielded, which it reads on its own task.
  private func until(_ condition: () -> Bool) async {
    for _ in 0..<100_000 where !condition() { await Task.yield() }
  }

  /// Moves the fake on to hold before the event at `index`, and waits for `condition`.
  private func next(
    _ link: FakeDiveComputerLink, holding index: Int?, until condition: () -> Bool = { true }
  ) async {
    link.holdBefore = index
    link.release()
    if index != nil { await held(link) }
    await until(condition)
  }

  @Test func aListingFromTheFingerprintCountsTheNewDivesAndNumbersTheDownload() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    let listing = DiveComputerListing(dives: 11, newDives: 3)
    link.scripts = [
      FakeDiveComputerLink.script(F.perdix, Array(F.perdixDownload.suffix(1))),
      FakeDiveComputerLink.script(F.perdix, listing: listing, Array(F.perdixDownload.prefix(2))),
    ]
    let model = model(session, link)
    try await download(model)

    // Not yet identified: connecting.
    link.holdBefore = 0
    model.connect(try #require(model.rows.first))
    await held(link)
    #expect(model.phase == .connecting)
    #expect(model.connectingText == "Connecting")
    #expect(DiveComputerButtonContent(model).accessibilityValue == "Connecting")

    // Identified, not yet listed: still connecting, the computer named, reading.
    await next(link, holding: 1) { model.identity != nil }
    #expect(model.phase == .connecting)
    #expect(model.identity == F.perdix)
    #expect(model.connectingText == "Reading")
    #expect(model.downloadingText == nil)
    #expect(model.countsText == nil)
    #expect(DiveComputerButtonContent(model).accessibilityValue == "Reading")

    await next(link, holding: 2) { model.listing != nil }
    #expect(model.phase == .downloading)
    #expect(model.countsText == "3 new dives out of 11 on this computer")
    #expect(model.downloadingText == "Downloading 1 of 3 new dives")
    #expect(model.progress == DiveComputerModel.startingProgress)

    await next(link, holding: 4) { model.divesDownloaded == 2 }
    #expect(model.downloadingText == "Downloading 3 of 3 new dives")
    #expect(model.progress == 2.0 / 3)
    #expect(
      DiveComputerButtonContent(model).accessibilityValue
        == "Downloading 3 of 3 new dives, 67 percent")

    await next(link, holding: nil)
    await model.settled()
    #expect(model.outcome?.sentence == "2 dives downloaded.")
    #expect(model.progress == 1)
    #expect(link.fingerprintsSet == [nil, F.fingerprint(1)])
  }

  /// A walk that takes dives the logbook holds counts every dive it takes in one count, without
  /// *new*, beside the computer's, the single and the plural.
  @Test(arguments: [(41, "41 dives", "dives"), (1, "1 dive", "dive")])
  func aListingThatTakesDivesTheLogbookHoldsCountsThemAllInOne(
    taken: Int, counted: String, noun: String
  ) async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    let listing = DiveComputerListing(dives: 55, newDives: taken, catchUp: 1)
    link.scripts = [
      FakeDiveComputerLink.script(F.perdix, Array(F.perdixDownload.suffix(1))),
      FakeDiveComputerLink.script(F.perdix, listing: listing, Array(F.perdixDownload.prefix(1))),
    ]
    let model = model(session, link)
    try await download(model)

    link.holdBefore = 2
    model.connect(try #require(model.rows.first))
    await held(link)
    await until { model.listing != nil }
    #expect(model.phase == .downloading)
    #expect(model.countsText == "\(counted) to download out of 55 on this computer")
    #expect(model.downloadingText == "Downloading 1 of \(taken) \(noun)")
    #expect(model.progress == DiveComputerModel.startingProgress)
    await next(link, holding: nil)
    await model.settled()
  }

  /// The time left starts from the pace the computer's earlier walks kept, moves to the walk's
  /// own once a dive is timed, and the walk's pace is kept with the earlier one.
  @Test func theTimeLeftIsReckonedFromTheKeptPaceThenTheWalksAndTheWalksIsKept() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    var record = DiveComputerRecord(identity: F.perdix, peripheral: F.perdixFound.id)
    let kept = DownloadPace(perDiveSecond: 0.1)
    record.downloadPace = kept
    record.answeredQuestion = true
    try computers(session).save(record)
    let listing = DiveComputerListing(
      dives: 11, newDives: 2,
      downloads: [
        .init(fingerprint: F.fingerprint(3), length: 1800),
        .init(fingerprint: F.fingerprint(2), length: 3600),
      ])
    link.scripts = [
      FakeDiveComputerLink.script(F.perdix, listing: listing, Array(F.perdixDownload.prefix(2)))
    ]
    let clock = MovingClock(F.moment)
    let model = model(session, link, clock: clock)
    link.holdBefore = 1
    model.connect(try await scanned(model))
    await held(link)
    #expect(model.timeLeftText(at: clock.now) == nil)

    await next(link, holding: 2) { model.listing != nil }
    #expect(model.timeLeftText(at: clock.now) == "About 9 minutes left")
    clock.pass(60)
    #expect(model.timeLeftText(at: clock.now) == "About 8 minutes left")

    clock.pass(60)
    await next(link, holding: 3) { model.divesDownloaded == 1 }
    // The first dive took 120 s for 1800 s of dive: 240 s for the next one's 3600.
    #expect(model.timeLeftText(at: clock.now) == "About 4 minutes left")
    // Kept already, so a walk that breaks off here still leaves it.
    #expect(
      computers(session).record(family: F.perdix.family, serial: F.perdix.serial)?.downloadPace
        == kept.merged(DownloadPace(perDiveSecond: 120.0 / 1800, perDive: 120)))

    clock.pass(300)
    await next(link, holding: nil)
    await model.settled()
    #expect(model.timeLeftText(at: clock.now) == nil)
    let stored = computers(session).record(family: F.perdix.family, serial: F.perdix.serial)
    #expect(
      stored?.downloadPace
        == kept.merged(DownloadPace(perDiveSecond: 420.0 / 5400, perDive: 210)))
  }

  /// While the walk waits for a lost link no time left shows, and the dive in flight across the
  /// wait is not timed, so the pace kept is the dives' before it.
  @Test func aLostLinkHidesTheTimeLeftAndTimesNoDiveAcrossIt() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    var record = DiveComputerRecord(identity: F.perdix, peripheral: F.perdixFound.id)
    let kept = DownloadPace(perDiveSecond: 0.1)
    record.downloadPace = kept
    record.answeredQuestion = true
    try computers(session).save(record)
    let listing = DiveComputerListing(
      dives: 11, newDives: 2,
      downloads: [
        .init(fingerprint: F.fingerprint(3), length: 1800),
        .init(fingerprint: F.fingerprint(2), length: 3600),
      ])
    let dives = Array(F.perdixDownload.prefix(2))
    link.scripts = [
      [
        .identified(F.perdix), .listing(listing), .dive(dives[0]), .linkLost, .linkBack,
        .dive(dives[1]), .finished(.init(.complete)),
      ]
    ]
    let clock = MovingClock(F.moment)
    let model = model(session, link, clock: clock)
    link.holdBefore = 2
    model.connect(try await scanned(model))
    await held(link)
    await until { model.listing != nil }

    clock.pass(120)
    await next(link, holding: 4) { model.linkLost }
    #expect(model.timeLeftText(at: clock.now) == nil)

    clock.pass(1000)
    await next(link, holding: 5) { !model.linkLost }
    #expect(model.timeLeftText(at: clock.now) == "About 4 minutes left")
    await next(link, holding: nil)
    await model.settled()
    #expect(
      computers(session).record(family: F.perdix.family, serial: F.perdix.serial)?.downloadPace
        == kept.merged(DownloadPace(perDiveSecond: 120.0 / 1800, perDive: 120)))
  }

  /// A computer's first download has no pace to go by: it reads as estimating until its first
  /// dive is timed, and as nothing once every dive it listed is in.
  @Test func aFirstDownloadEstimatesUntilItsFirstDiveIsTimed() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    var record = DiveComputerRecord(identity: F.perdix, peripheral: F.perdixFound.id)
    record.answeredQuestion = true
    try computers(session).save(record)
    let listing = DiveComputerListing(
      dives: 2, newDives: 2,
      downloads: [
        .init(fingerprint: F.fingerprint(3), length: 1800),
        .init(fingerprint: F.fingerprint(2), length: 3600),
      ])
    link.scripts = [
      FakeDiveComputerLink.script(F.perdix, listing: listing, Array(F.perdixDownload.prefix(2)))
    ]
    let clock = MovingClock(F.moment)
    let model = model(session, link, clock: clock)
    link.holdBefore = 2
    model.connect(try await scanned(model))
    await held(link)
    await until { model.listing != nil }
    #expect(model.timeLeftText(at: clock.now) == "Estimating time left…")

    clock.pass(120)
    await next(link, holding: 3) { model.divesDownloaded == 1 }
    #expect(model.timeLeftText(at: clock.now) == "About 4 minutes left")

    clock.pass(240)
    await next(link, holding: 4) { model.divesDownloaded == 2 }
    #expect(model.timeLeftText(at: clock.now) == nil)
    await next(link, holding: nil)
    await model.settled()
  }

  @Test func aListingWithNoFingerprintCountsTheComputersDivesAndNeverPassesTheTotal() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    // A listing short of what the walk delivers still never reads past its total.
    link.scripts = [
      FakeDiveComputerLink.script(
        F.perdix, listing: .init(dives: 1, newDives: 1), F.perdixDownload)
    ]
    link.holdBeforeEnd = true
    let model = model(session, link)
    model.connect(try await scanned(model))
    await held(link)
    await until { model.divesDownloaded == 3 }
    #expect(model.countsText == "1 dive on this computer")
    #expect(model.downloadingText == "Downloading 1 of 1 new dive")
    #expect(model.progress == 1)
    link.release()
    await model.settled()
    #expect(model.outcome?.kind == .kept)
  }

  @Test func skippedEntriesFillTheBarButNotTheCounter() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    let sports = [
      NauticEntrySport(id: 0x13, sport: 3), NauticEntrySport(id: 0x12, sport: 51),
      NauticEntrySport(id: 0x11, sport: 51),
    ]
    link.scripts = [
      [
        .identified(F.ocean), .watchZone(F.helsinki),
        .listing(.init(dives: 2, newDives: 2, sports: sports)),
        .skipped(fingerprint: F.fingerprint(0x13)),
      ] + F.oceanDownload.map { .dive($0) } + [.finished(.init(.complete))]
    ]
    link.holdBefore = 4
    let model = model(session, link)
    model.connect(try await scanned(model))
    await held(link)
    await until { model.phase == .downloading }
    #expect(model.downloadingText == "Downloading 1 of 2 new dives")
    #expect(model.countsText == "2 dives on this computer")
    // The skipped run moves nothing: the bar counts the dives, as the line does.
    await next(link, holding: 5) { model.divesDownloaded == 1 }
    #expect(model.progress == 0.5)
    await next(link, holding: nil)
    await model.settled()
    #expect(model.outcome?.sentence == "2 dives downloaded.")
    let record = computers(session).record(family: .suuntoNautic, serial: "253810000400")
    #expect(record?.fingerprint == F.fingerprint(0x13))
    #expect(record?.nauticSports == sports)
  }

  /// A walk that lists no new dive keeps the connecting state and says what the computer holds;
  /// what it learned of the entries is kept although nothing was walked, and handed to the next.
  @Test func aListingOfNoNewDiveSaysHowManyTheComputerHoldsAndKeepsTheSports() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    let before = [NauticEntrySport(id: 0x12, sport: 51)]
    let after = [NauticEntrySport(id: 0x14, sport: 3)] + before
    link.scripts = [
      FakeDiveComputerLink.script(F.ocean, Array(F.oceanDownload.prefix(1)), zone: F.helsinki),
      [
        .identified(F.ocean), .listing(.init(dives: 1, newDives: 0, sports: before)),
        .skipped(fingerprint: F.fingerprint(0x13)), .finished(.init(.complete)),
      ],
      [
        .identified(F.ocean), .listing(.init(dives: 1, newDives: 0, sports: after)),
        .finished(.init(.complete)),
      ],
      [
        .identified(F.ocean), .listing(.init(dives: 1, newDives: 0, sports: after)),
        .finished(.init(.cancelled)),
      ],
    ]
    let model = model(session, link)
    let ocean = { computers(session).record(family: .suuntoNautic, serial: "253810000400") }
    try await download(model)
    #expect(ocean()?.nauticSports == nil)

    link.holdBefore = 3
    model.connect(try #require(model.rows.first))
    await held(link)
    await until { model.listing != nil }
    #expect(model.listing?.newDives == 0)
    #expect(model.phase == .connecting)
    #expect(model.connectingText == "Reading")
    #expect(model.downloadingText == nil)
    #expect(model.countsText == nil)
    await next(link, holding: nil)
    await model.settled()
    #expect(model.outcome?.kind == .nothingNew)
    #expect(
      model.outcome?.sentence == "No new dives since 25 October. 1 dive on this computer.")
    #expect(ocean()?.fingerprint == F.fingerprint(0x13))
    #expect(ocean()?.nauticSports == before)

    // Nothing walked, an entry learned: the record keeps it.
    try await download(model)
    #expect(model.outcome?.kind == .nothingNew)
    #expect(ocean()?.nauticSports == after)
    #expect(ocean()?.fingerprint == F.fingerprint(0x13))

    // A walk cancelled past its listing keeps what it learned, and moves no fingerprint.
    var record = try #require(ocean())
    record.nauticSports = before
    try computers(session).save(record)
    try await download(model)
    #expect(model.outcome?.kind == .cancelled)
    #expect(ocean()?.nauticSports == after)
    #expect(ocean()?.fingerprint == F.fingerprint(0x13))
    #expect(link.sportsRemembered == [nil, nil, before, before])
  }

  /// A walk that listed pairs the computer however it ends, with what it learned, and moves no
  /// fingerprint unless it completed; one that ends before its listing has paired it at the
  /// connection.
  @Test func aWalkCancelledOrFailedPastItsListingPairsTheComputer() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    let first: [NauticEntrySport] = [
      NauticEntrySport(id: 0x13, sport: 3), NauticEntrySport(id: 0x12, sport: 51),
    ]
    let second: [NauticEntrySport] = [NauticEntrySport(id: 0x14, sport: 51)] + first
    link.scripts = [
      [
        .identified(F.ocean), .watchZone(F.helsinki),
        .listing(.init(dives: 1, newDives: 1, sports: first)),
        .finished(.init(.cancelled)),
      ],
      [
        .identified(F.ocean),
        .listing(.init(dives: 2, newDives: 2, sports: second)),
        .finished(.init(.failed(status: "DC_STATUS_IO"))),
      ],
      [.identified(F.ocean), .finished(.init(.cancelled))],
    ]
    let model = model(session, link)
    let ocean = { computers(session).record(family: .suuntoNautic, serial: "253810000400") }

    try await download(model)
    #expect(model.outcome?.kind == .cancelled)
    let paired = try #require(ocean())
    #expect(paired.fingerprint == nil)
    #expect(paired.lastDownloaded == nil)
    #expect(paired.nauticSports == first)
    #expect(paired.peripheral == F.oceanFound.id)
    #expect(model.paired.map(\.title) == ["Suunto Ocean"])

    try await download(model)
    #expect(model.outcome?.kind == .failed)
    #expect(ocean()?.nauticSports == second)
    #expect(ocean()?.fingerprint == nil)
    #expect(link.sportsRemembered == [nil, first])
    #expect(link.fingerprintsSet == [nil, nil])

    computers(session).forget(try #require(ocean()))
    try await download(model)
    #expect(model.outcome?.kind == .cancelled)
    #expect(ocean() != nil)
    #expect(ocean()?.fingerprint == nil)
    #expect(ocean()?.nauticSports == nil)
  }

  @Test func aCancelledTimeZoneQuestionStillPairsTheComputer() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    let sports: [NauticEntrySport] = [
      NauticEntrySport(id: 0x12, sport: 51), NauticEntrySport(id: 0x11, sport: 51),
    ]
    link.scripts = [
      FakeDiveComputerLink.script(
        F.ocean, listing: .init(dives: 2, newDives: 2, sports: sports),
        F.oceanDownload)
    ]
    let model = model(session, link)
    model.connect(try await scanned(model))
    await until { model.phase == .askingTimeZone }
    #expect(model.phase == .askingTimeZone)
    model.cancel()
    await model.settled()

    #expect(model.outcome?.kind == .cancelled)
    #expect(archives(session).isEmpty)
    let record = try #require(
      computers(session).record(family: .suuntoNautic, serial: "253810000400"))
    #expect(record.fingerprint == nil)
    #expect(record.lastDownloaded == nil)
    #expect(record.nauticSports == sports)
  }

  /// The record's sports reach the walk whether or not it has a fingerprint to set, and under
  /// *Choose dives to download*; no fingerprint is set in either case.
  @Test func rememberedSportsReachTheWalkWithNoFingerprintToSet() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    let sports: [NauticEntrySport] = [
      NauticEntrySport(id: 0x14, sport: 3), NauticEntrySport(id: 0x13, sport: 51),
    ]
    let skipsTheRun: [DiveComputerDownloadEvent] = [
      .identified(F.ocean),
      .listing(.init(dives: 1, newDives: 0, sports: sports)),
      .skipped(fingerprint: F.fingerprint(0x14)), .finished(.init(.complete)),
    ]
    let nothingNew: [DiveComputerDownloadEvent] = [
      .identified(F.ocean),
      .listing(.init(dives: 1, newDives: 0, sports: sports)),
      .finished(.init(.complete)),
    ]
    link.scripts = [skipsTheRun, nothingNew]
    var record = DiveComputerRecord(identity: F.ocean)
    record.nauticSports = sports
    try computers(session).save(record)
    let model = model(session, link)
    let ocean = { computers(session).record(family: .suuntoNautic, serial: "253810000400") }

    // Sports and no fingerprint.
    try await download(model)
    #expect(ocean()?.fingerprint == F.fingerprint(0x14))

    // A fingerprint to set, then *Choose dives to download*.
    try await download(model)
    #expect(model.outcome?.kind == .nothingNew)
    model.chooseDives()
    await model.settled()

    let set: [Data?] = [nil, F.fingerprint(0x14), nil]
    #expect(link.fingerprintsSet == set)
    let remembered: [[NauticEntrySport]?] = [sports, sports, sports]
    #expect(link.sportsRemembered == remembered)
  }

  @Test func aBusyComputerIsWaitedForUntilItSaysItIsFree() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    link.scripts = [
      [
        .identified(F.ocean), .watchZone(F.helsinki), .busy(.reported), .busy(.free),
        .listing(.init(dives: 2, newDives: 2)),
      ] + F.oceanDownload.map { .dive($0) } + [.finished(.init(.complete))]
    ]
    link.holdBefore = 3
    let model = model(session, link)
    model.connect(try await scanned(model))
    await held(link)
    await until { model.computerBusy }
    #expect(model.phase == .connecting)
    #expect(model.waitingText == "This computer is busy. The download starts when it is free.")
    let content = DiveComputerButtonContent(model)
    #expect(content.ring == .indeterminate)
    #expect(content.state == .working)
    #expect(content.accessibilityValue == model.waitingText)

    await next(link, holding: 4) { !model.computerBusy }
    #expect(model.phase == .connecting)
    #expect(model.waitingText == nil)
    #expect(model.connectingText == "Reading")
    #expect(DiveComputerButtonContent(model).accessibilityValue == "Reading")
    await next(link, holding: nil)
    await model.settled()
    #expect(model.outcome?.sentence == "2 dives downloaded.")
  }

  @Test func withoutAListingTheScreenReadsAsBeforeOnceTheWalkStarts() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    link.scripts = [FakeDiveComputerLink.script(F.perdix, F.perdixDownload)]
    link.holdBefore = 1
    let model = model(session, link)
    model.connect(try await scanned(model))
    await held(link)
    await until { model.identity != nil }
    #expect(model.phase == .connecting)
    await next(link, holding: 3) { model.divesDownloaded == 1 }
    #expect(model.phase == .downloading)
    #expect(model.countsText == nil)
    #expect(model.downloadingText == "Downloading dive 2")
    #expect(model.progress == 0.25)
    await next(link, holding: nil)
    await model.settled()
    #expect(model.outcome?.kind == .kept)
  }

  @Test func aWalkKeepsTheHardwareItReadAndALaterWalkThatReadsNoneLeavesIt() async throws {
    let session = try await session(try ImportServer())
    let identified = DiveComputerIdentity(
      family: F.perdix.family, vendor: F.perdix.vendor, product: F.perdix.product,
      serial: F.perdix.serial, firmware: F.perdix.firmware, hardware: "0B0B",
      familyNumber: F.perdix.familyNumber, modelNumber: F.perdix.modelNumber)
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    link.scripts = [
      FakeDiveComputerLink.script(
        identified, listing: .init(dives: 3, newDives: 0), []),
      FakeDiveComputerLink.script(
        F.perdix, listing: .init(dives: 3, newDives: 0), []),
    ]
    let model = model(session, link)
    for _ in 0..<2 {
      model.connect(try await scanned(model))
      await model.settled()
      let record = computers(session).record(family: .shearwaterPetrel, serial: "D9772626")
      #expect(record?.hardware == "0B0B")
    }
  }

  @Test func forgettingAComputerTheScanSeesPutsItAmongTheFound() async throws {
    let session = try await session(try ImportServer())
    let record = DiveComputerRecord(identity: F.perdix, peripheral: F.perdixFound.id)
    try computers(session).save(record)
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    let model = model(session, link)
    _ = try await scanned(model)
    #expect(model.paired.map(\.id) == [record.id])
    #expect(model.unpairedRows.isEmpty)

    model.forget(record)
    #expect(model.paired.isEmpty)
    #expect(model.unpairedRows.map(\.computer) == [F.perdixFound])
    #expect(computers(session).record(family: .shearwaterPetrel, serial: "D9772626") == nil)
  }

  /// The record is saved once the computer is identified, so the screen lists it as paired while
  /// the first download runs.
  @Test func aConnectionPairsTheComputerWhileTheFirstDownloadRuns() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    link.scripts = [
      FakeDiveComputerLink.script(
        F.perdix, listing: .init(dives: 3, newDives: 3), F.perdixDownload)
    ]
    link.holdBefore = 1
    let model = model(session, link)
    model.connect(try await scanned(model))
    await held(link)
    await until { model.identity != nil }
    let record = computers(session).record(family: .shearwaterPetrel, serial: "D9772626")
    #expect(record != nil)
    #expect(record?.fingerprint == nil)
    #expect(record?.peripheral == F.perdixFound.id)
    #expect(model.paired.map(\.title) == ["Shearwater Perdix 3"])

    await next(link, holding: nil)
    await model.settled()
    #expect(model.outcome?.kind == .kept)
    let kept = computers(session).record(family: .shearwaterPetrel, serial: "D9772626")
    #expect(kept?.fingerprint == F.fingerprint(3))
  }

  /// A computer that says it is busy while the download runs shows the waiting line in place of
  /// the counter, which says the download continues once a dive has downloaded.
  @Test func aBusyWatchDuringTheDownloadShowsTheWaitingLineInPlaceOfTheCounter() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    let dives = F.oceanDownload
    link.scripts = [
      [
        .identified(F.ocean), .watchZone(F.helsinki),
        .listing(.init(dives: 2, newDives: 2)), .busy(.reported), .busy(.free),
        .dive(dives[0]), .busy(.reported), .busy(.free), .dive(dives[1]),
        .finished(.init(.complete)),
      ]
    ]
    link.holdBefore = 4
    let model = model(session, link)
    model.connect(try await scanned(model))
    await held(link)
    await until { model.computerBusy }
    #expect(model.phase == .downloading)
    #expect(model.waitingText == "This computer is busy. The download starts when it is free.")
    #expect(model.progress == DiveComputerModel.startingProgress)
    let before = DiveComputerButtonContent(model)
    #expect(before.ring == .fraction(DiveComputerModel.startingProgress))
    #expect(before.accessibilityValue == model.waitingText)

    await next(link, holding: 7) { model.divesDownloaded == 1 && model.computerBusy }
    #expect(
      model.waitingText == "This computer is busy. The download continues when it is free.")
    #expect(model.progress == 0.5)
    #expect(DiveComputerButtonContent(model).accessibilityValue == model.waitingText)

    await next(link, holding: 8) { !model.computerBusy }
    #expect(model.waitingText == nil)
    #expect(model.downloadingText == "Downloading 2 of 2 new dives")
    await next(link, holding: nil)
    await model.settled()
    #expect(model.outcome?.sentence == "2 dives downloaded.")
  }

  /// Once another app's handshake broke a transfer, connecting or downloading, the waiting line
  /// names what frees the computer, in place of the counter, and stays through the retries and
  /// the listing until a dive arrives.
  @Test func anotherAppsHandshakeShowsItsLineUntilADiveArrives() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    let dives = F.oceanDownload
    link.scripts = [
      [
        .identified(F.ocean), .watchZone(F.helsinki), .busy(.otherApp),
        .listing(.init(dives: 2, newDives: 2)), .busy(.otherApp),
        .dive(dives[0]), .busy(.otherApp), .dive(dives[1]), .finished(.init(.complete)),
      ]
    ]
    let line = "This computer is busy. Closing other apps that use it lets the download go on."
    link.holdBefore = 3
    let model = model(session, link)
    model.connect(try await scanned(model))
    await held(link)
    await until { model.otherAppHandshaking }
    #expect(model.phase == .connecting)
    #expect(model.waitingText == line)
    #expect(DiveComputerButtonContent(model).accessibilityValue == line)

    await next(link, holding: 5) { model.listing != nil }
    #expect(model.phase == .downloading)
    #expect(model.waitingText == line)
    #expect(DiveComputerButtonContent(model).accessibilityValue == line)

    await next(link, holding: 6) { model.divesDownloaded == 1 }
    #expect(!model.otherAppHandshaking)
    #expect(model.waitingText == nil)
    #expect(model.downloadingText == "Downloading 2 of 2 new dives")

    await next(link, holding: 7) { model.otherAppHandshaking }
    #expect(model.waitingText == line)
    await next(link, holding: nil)
    await model.settled()
    #expect(model.outcome?.sentence == "2 dives downloaded.")
  }

  /// While the walk waits for a lost link, connecting or downloading, its line stands in for the
  /// counter and for the busy lines, and goes at the return; the computer's busy answer goes with
  /// the link, and another app's breaking shows again after.
  @Test func aLostLinkShowsItsLineUntilTheComputerIsBack() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    let dives = F.oceanDownload
    link.scripts = [
      [
        .identified(F.ocean), .watchZone(F.helsinki), .busy(.reported), .linkLost, .linkBack,
        .listing(.init(dives: 2, newDives: 2)), .dive(dives[0]), .busy(.otherApp), .linkLost,
        .linkBack, .dive(dives[1]), .finished(.init(.complete)),
      ]
    ]
    let lost =
      "The connection to this computer was lost. The download continues when it is back in range"
      + " with its Bluetooth on."
    link.holdBefore = 4
    let model = model(session, link)
    model.connect(try await scanned(model))
    await held(link)
    await until { model.linkLost }
    #expect(link.opened.map(\.waitsForLink) == [true])
    #expect(model.phase == .connecting)
    #expect(!model.computerBusy)
    #expect(model.waitingText == lost)
    #expect(DiveComputerButtonContent(model).accessibilityValue == lost)
    let record = try #require(model.paired.first?.record)
    #expect(model.status(record) == "Waiting for this computer to reconnect")

    await next(link, holding: 9) { model.linkLost && model.divesDownloaded == 1 }
    #expect(model.phase == .downloading)
    #expect(model.waitingText == lost)
    #expect(DiveComputerButtonContent(model).accessibilityValue == lost)
    #expect(model.status(record) == "Waiting for this computer to reconnect")

    await next(link, holding: 10) { !model.linkLost }
    #expect(
      model.waitingText
        == "This computer is busy. Closing other apps that use it lets the download go on.")
    #expect(model.status(record) == "Waiting until this computer is free")
    await next(link, holding: nil)
    await model.settled()
    #expect(model.outcome?.sentence == "2 dives downloaded.")
  }

  /// The walk is handed the dives of the archives waiting under its own mark; a refused reading
  /// carries no uuid there, so it is downloaded again.
  @Test func aDiveWaitingUnderTheWalksMarkReachesTheWalkAsWaiting() async throws {
    let server = try ImportServer()
    let first = try await session(server)
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    link.scripts = [FakeDiveComputerLink.script(F.perdix, F.perdixDownload)]
    let model = model(first, link)
    try await download(model)
    try await download(model)
    #expect(!link.waitingTests[0](F.perdix, F.fingerprint(3)))
    let waiting = link.waitingTests[1]
    #expect(waiting(F.perdix, F.fingerprint(3)))
    #expect(waiting(F.perdix, F.fingerprint(2)))
    #expect(!waiting(F.perdix, F.fingerprint(1)))
    #expect(!waiting(F.ocean, F.fingerprint(3)))

    // Signed in again before the account loads: the marked walk is not told them.
    let later = try await session(server, loaded: false)
    try await download(self.model(later, link))
    #expect(!link.waitingTests[2](F.perdix, F.fingerprint(3)))
  }

  private func perdix(_ fingerprint: UInt8) -> DownloadedDive {
    DownloadedDive(
      identity: F.perdix, fingerprint: F.fingerprint(fingerprint),
      bytes: Data("perdix dive \(fingerprint)".utf8), reading: .dive(F.perdixDive))
  }

  /// A completed walk whose every new dive already waits on the phone says so, offers *Choose
  /// dives to download*, and moves the fingerprint past them; one whose new dives the server has
  /// answered for has nothing new.
  @Test func aWalkWhoseEveryNewDiveIsWaitingSaysSo() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    let skipped: [DiveComputerDownloadEvent] = [
      .identified(F.perdix), .listing(.init(dives: 11, newDives: 0)),
      .skipped(fingerprint: F.fingerprint(3)), .skipped(fingerprint: F.fingerprint(2)),
      .finished(.init(.complete, waiting: 2)),
    ]
    link.scripts = [
      FakeDiveComputerLink.script(F.perdix, F.perdixDownload, end: .init(.cancelled)), skipped,
    ]
    let model = model(session, link)
    try await download(model)
    #expect(archives(session).count == 1)

    try await download(model)
    #expect(model.outcome?.kind == .alreadyWaiting)
    #expect(model.outcome?.sentence == "2 dives waiting to upload. 11 dives on this computer.")
    #expect(model.outcome?.offersChoosing == true)
    let perdix = { computers(session).record(family: .shearwaterPetrel, serial: "D9772626") }
    #expect(perdix()?.fingerprint == F.fingerprint(3))

    // Answered for and gone from the phone, the same dives are nothing new.
    let downloads = DownloadStore(
      store: session.store, origin: ImportServer.origin, account: ImportServer.accountA)
    let archive = try #require(downloads.archives().first)
    try downloads.deliver(archive.dives, of: archive.record)
    downloads.remove(archive)
    var record = try #require(perdix())
    record.fingerprint = nil
    try computers(session).save(record)
    try await download(model)
    #expect(model.outcome?.kind == .nothingNew)
    #expect(model.outcome?.sentence == "No new dives since 25 October. 11 dives on this computer.")
  }

  @Test func entriesThatCouldNotBeDownloadedAreNamedInTheOutcome() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    let dives = F.perdixDownload
    link.scripts = [
      [
        .identified(F.perdix), .listing(.init(dives: 3, newDives: 3)),
        .dive(dives[0]), .skipped(fingerprint: F.fingerprint(7)), .dive(dives[1]),
        .finished(.init(.complete, notDownloaded: 1)),
      ],
      [
        .identified(F.perdix), .listing(.init(dives: 5, newDives: 2)),
        .skipped(fingerprint: F.fingerprint(9)), .skipped(fingerprint: F.fingerprint(8)),
        .finished(.init(.failed(status: "DC_STATUS_TIMEOUT"), notDownloaded: 2)),
      ],
    ]
    let model = model(session, link)
    try await download(model)
    #expect(model.outcome?.sentence == "2 dives downloaded. 1 dive could not be downloaded.")
    #expect(model.outcome?.offersChoosing == false)
    try await download(model)
    #expect(
      model.outcome?.sentence
        == "The download stopped: DC_STATUS_TIMEOUT. 2 dives could not be downloaded.")
  }

  /// A completed walk that delivered nothing and left entries out says neither that there are no
  /// dives nor that there are none new, and offers *Choose dives to download*, which lists them
  /// again.
  @Test func aWalkThatOnlyLeftEntriesOutSaysSoAndOffersChoosing() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    link.scripts = [
      [
        .identified(F.perdix), .listing(.init(dives: 3, newDives: 1)),
        .skipped(fingerprint: F.fingerprint(7)), .finished(.init(.complete, notDownloaded: 1)),
      ],
      [
        .identified(F.perdix), .listing(.init(dives: 3, newDives: 1)),
        .skipped(fingerprint: F.fingerprint(8)), .skipped(fingerprint: F.fingerprint(7)),
        .finished(.init(.complete, waiting: 1, notDownloaded: 1)),
      ],
    ]
    let model = model(session, link)
    try await download(model)
    #expect(model.outcome?.kind == .notDownloaded)
    #expect(
      model.outcome?.sentence == "1 dive could not be downloaded. 3 dives on this computer.")
    #expect(model.outcome?.offersChoosing == true)
    #expect(DiveComputerButtonContent(model).state == .failed)

    model.chooseDives()
    await model.settled()
    #expect(
      model.outcome?.sentence == "1 dive could not be downloaded. 3 dives on this computer.")
    let set: [Data?] = [nil, nil]
    #expect(link.fingerprintsSet == set)
  }

  /// A computer's page draws a running walk of it in place of its download buttons, and a
  /// finished one as its outcome above them, which another computer's page does not draw.
  @Test func aComputersPageDrawsItsWalkInPlaceOfTheButtonsAndItsOutcomeAboveThem() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.scripts = [
      FakeDiveComputerLink.script(F.perdix, F.perdixDownload),
      FakeDiveComputerLink.script(F.perdix, []),
    ]
    let perdix = DiveComputerRecord(identity: F.perdix, peripheral: F.perdixFound.id)
    let ocean = DiveComputerRecord(identity: F.ocean, peripheral: F.oceanFound.id)
    try computers(session).save(perdix)
    try computers(session).save(ocean)
    let model = model(session, link)
    await model.appeared()
    await model.watch()
    #expect(model.pageWalk(perdix) == .none)

    model.download(perdix, choosing: false)
    await model.settled()
    link.holdBeforeEnd = true
    model.download(perdix, choosing: false)
    await link.untilHeld()
    #expect(model.pageWalk(perdix) == .running)
    #expect(model.pageWalk(ocean) == .none)
    #expect(!model.canDownload(perdix))

    link.release()
    await model.settled()
    let outcome = try #require(model.outcome)
    #expect(outcome.kind == .nothingNew)
    #expect(outcome.offersChoosing)
    #expect(model.pageWalk(perdix) == .finished(outcome))
    #expect(model.canDownload(perdix))
    #expect(model.pageWalk(ocean) == .none)
  }

  private func startedAt(_ session: Session, _ archive: DownloadArchive) throws -> [String?] {
    let downloads = DownloadStore(
      store: session.store, origin: ImportServer.origin, account: ImportServer.accountA)
    let reader = try ZipReader(downloads.url(for: archive))
    let entry = try #require(reader.entries.first { $0.name == "logbook.divejson" })
    let json = try #require(ArchiveJSON.parse(try reader.read(entry)))
    return (json["dives"]?.arrayValue ?? []).map { $0["started_at"]?.stringValue }
  }

  // MARK: - Which dives to download

  /// A listing of two Ocean dives, an hour and half an hour long, each new.
  private var oceanListing: DiveComputerListing {
    DiveComputerListing(
      dives: 2, newDives: 2,
      downloads: [
        .init(fingerprint: F.fingerprint(0x12), length: 3600),
        .init(fingerprint: F.fingerprint(0x11), length: 1800),
      ])
  }

  /// No route, so the logbook is not checked; a Nautic computer with no pace is reckoned at the
  /// family's first, three minutes for an hour of diving.
  @Test func theQuestionCountsTheDivesAndReckonsTheirTimeAndTheListCountsTheChosen() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    link.scripts = [FakeDiveComputerLink.script(F.ocean, listing: oceanListing, F.oceanDownload)]
    let model = model(session, link)
    model.connect(try await scanned(model))
    for _ in 0..<10_000 where model.choice == nil { await Task.yield() }

    #expect(model.phase == .choosingDives)
    #expect(model.choice?.stage == .question)
    #expect(
      model.questionDetail
        == "2 dives on this computer. Downloading them takes about 5 minutes.")
    #expect(model.choice?.checked == false)
    #expect(model.downloadAllText == "Download all 2 dives")

    model.showList()
    #expect(model.choice?.stage == .list)
    #expect(model.chosenText == "0 of 2 dives chosen")
    #expect(model.chosenCount == 0)
    #expect(model.choiceSections(units: .metric).map(\.heading) == ["Dives on this computer"])
    let rows = model.choiceSections(units: .metric).flatMap(\.rows)
    #expect(rows.map(\.fingerprint) == oceanListing.downloads.map(\.fingerprint))
    #expect(rows.allSatisfy { !$0.chosen })
    model.toggle(F.fingerprint(0x12))
    #expect(model.chosenText == "1 of 2 dives chosen · About 3 minutes to download")
    #expect(model.choiceSections(units: .metric).flatMap(\.rows).map(\.chosen) == [true, false])
    model.chooseAll()
    #expect(model.choseAll)
    model.chooseNone()
    #expect(model.chosenCount == 0)
    // Nothing chosen downloads nothing: the list's button waits for a dive.
    model.downloadChosen()
    #expect(model.choice != nil)
    model.cancel()
    await model.settled()
    #expect(model.outcome?.kind == .cancelled)
    #expect(archives(session).isEmpty)
  }

  /// The question counts the dives the logbook holds without the computer's original beside those
  /// it lacks, and reckons all of them; the list holds both kinds, each under its heading, and its
  /// count and *Choose all* cover both.
  @Test func theQuestionAndTheListCountTheDivesToUpdateBesideTheRest() async throws {
    let server = try ImportServer()
    let session = try await session(server, routed: true)
    let link = FakeDiveComputerLink()
    link.found = [F.oceanFound]
    server.holdInLogbook(
      [],
      withoutOriginal: [
        DiveComputerArchive.diveUUID(F.ocean, fingerprint: F.fingerprint(0x11)): UUID()
      ])
    // With the starts the server is asked with.
    let listing = DiveComputerListing(
      dives: 2, newDives: 2,
      downloads: oceanListing.downloads.map {
        .init(
          fingerprint: $0.fingerprint,
          facts: ListedDiveFacts(
            start: .instant(F.moment.addingTimeInterval(-86_400), offsetSeconds: 10_800),
            length: $0.length))
      })
    link.scripts = [FakeDiveComputerLink.script(F.ocean, listing: listing, F.oceanDownload)]
    let model = model(session, link, waits: true)
    model.connect(try await scanned(model))
    for _ in 0..<10_000 where model.choice == nil { await Task.yield() }

    #expect(model.choice?.checked == true)
    #expect(
      model.questionDetail
        == "1 dive on this computer is not in your logbook. 1 dive in your logbook can be updated"
        + " with data from this computer. Downloading them takes about 5 minutes.")
    #expect(model.downloadAllText == "Download all 2 dives")

    model.showList()
    let sections = model.choiceSections(units: .metric)
    #expect(sections.map(\.heading) == ["Dives not in your logbook", "Dives to update"])
    #expect(sections.map(\.line) == [nil, DiveComputerText.toUpdateLine])
    #expect(
      sections.map { $0.rows.map(\.fingerprint) } == [[F.fingerprint(0x12)], [F.fingerprint(0x11)]])
    model.toggle(F.fingerprint(0x11))
    #expect(model.chosenText == "1 of 2 dives chosen · About 2 minutes to download")
    model.chooseAll()
    #expect(model.chosenCount == 2)
    #expect(model.choseAll)
    model.cancel()
    await model.settled()
  }

  @Test func aShearwaterWithNoPaceIsAskedWithTheCountAlone() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    let listing = DiveComputerListing(
      dives: 1, newDives: 1, downloads: [.init(fingerprint: F.fingerprint(3), length: 1800)])
    link.scripts = [
      FakeDiveComputerLink.script(F.perdix, listing: listing, Array(F.perdixDownload.prefix(1)))
    ]
    let model = model(session, link)
    model.connect(try await scanned(model))
    for _ in 0..<10_000 where model.choice == nil { await Task.yield() }
    #expect(model.questionDetail == "1 dive on this computer.")
    #expect(model.downloadAllText == "Download 1 dive")
    model.downloadAllListed()
    await model.settled()
    #expect(model.outcome?.kind == .kept)
  }

  @Test func onlyFutureDivesTakesNoneAndTheNextDownloadFindsNothingNew() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.perdixFound]
    let dives = Array(F.perdixDownload.prefix(2))
    let listing = DiveComputerListing(
      dives: 2, newDives: 2, downloads: dives.map { .init(fingerprint: $0.fingerprint, length: 60) }
    )
    link.scripts = [
      FakeDiveComputerLink.script(F.perdix, listing: listing, dives),
      FakeDiveComputerLink.script(F.perdix, []),
    ]
    let model = model(session, link)
    model.connect(try await scanned(model))
    for _ in 0..<10_000 where model.choice == nil { await Task.yield() }
    model.onlyFutureDives()
    await model.settled()
    #expect(model.outcome?.sentence == DiveComputerText.onlyFutureChosen)
    #expect(archives(session).isEmpty)

    try await download(model)
    #expect(model.choice == nil)
    #expect(link.fingerprintsSet.last == F.fingerprint(3))
    #expect(model.outcome?.kind == .nothingNew)
  }

  /// The list is offered only for a computer whose walk lists its dives before reading them; any
  /// other is downloaded whole, and its words say so.
  @Test func onlyAComputerWhoseWalkListsItsDivesIsOfferedTheList() async throws {
    let session = try await session(try ImportServer())
    let model = model(session, FakeDiveComputerLink())
    let perdix = DiveComputerRecord(identity: F.perdix)
    let other = DiveComputerRecord(identity: F.mares)
    #expect(model.canChoose(perdix))
    #expect(model.canChoose(DiveComputerRecord(identity: F.ocean)))
    #expect(!model.canChoose(other))
    #expect(DiveComputerText.forgetMessage(perdix).contains("asks which of its dives"))
    #expect(DiveComputerText.forgetMessage(other).contains("takes all of its dives"))
    #expect(
      DiveComputerText.removeDownloadWarning(record: perdix.id).contains(
        DiveComputerText.chooseDives))
    #expect(
      DiveComputerText.removeDownloadWarning(record: other.id).contains(
        DiveComputerText.downloadAll))
    #expect(
      DiveComputerText.removeDownloadWarning(record: nil).contains(DiveComputerText.downloadAll))
    #expect(!other.awaitsQuestion)
    #expect(perdix.awaitsQuestion)
  }

  /// A computer of a family that lists nothing is downloaded as it always was: its first
  /// download takes every dive unasked, and a download that took nothing offers *Download all
  /// dives*, which sets the fingerprint aside.
  @Test func aComputerWhoseFamilyListsNothingKeepsDownloadAllDives() async throws {
    let session = try await session(try ImportServer())
    let link = FakeDiveComputerLink()
    link.found = [F.maresFound]
    link.scripts = [
      FakeDiveComputerLink.script(F.mares, F.maresDownload),
      FakeDiveComputerLink.script(F.mares, []),
      FakeDiveComputerLink.script(F.mares, Array(F.maresDownload.prefix(1))),
    ]
    let model = model(session, link)
    try await download(model)
    #expect(model.outcome?.kind == .kept)
    try await download(model)
    #expect(model.outcome?.kind == .nothingNew)
    #expect(model.offersDownloadAll)
    #expect(!model.offersChoosing)

    model.downloadAll()
    await model.settled()
    #expect(link.fingerprintsSet == [nil, F.fingerprint(3), nil])
    #expect(model.outcome?.kind == .kept)
  }
}
