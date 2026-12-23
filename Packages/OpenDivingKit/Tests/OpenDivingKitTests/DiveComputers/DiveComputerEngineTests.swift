import Foundation
import Synchronization
import Testing

@testable import OpenDivingKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// A notifier that keeps what it was given to post, and counts the times it asked.
@MainActor
final class FakeNotifier: DiveComputerNotifier {
  private(set) var posted: [DiveComputerNotice] = []
  private(set) var asked = 0

  func post(_ notice: DiveComputerNotice) { posted.append(notice) }
  func hasAsked() async -> Bool { asked > 0 }
  func ask() async { asked += 1 }
}

/// A clock a test moves on, and what sleeps on it: a sleep returns once the clock reads its end,
/// or throws when its task is cancelled.
final class MovingClock: Sendable {
  private struct State {
    var now: Date
    var sleepers: [UUID: (end: Date, wake: CheckedContinuation<Void, any Error>)] = [:]
  }

  private let state: Mutex<State>

  init(_ start: Date) { state = Mutex(State(now: start)) }

  var now: Date { state.withLock { $0.now } }

  /// How many sleeps wait on the clock.
  var sleeping: Int { state.withLock { $0.sleepers.count } }

  func pass(_ seconds: TimeInterval) {
    let due = state.withLock { state in
      state.now += seconds
      let due = state.sleepers.filter { $0.value.end <= state.now }
      for id in due.keys { state.sleepers[id] = nil }
      return due.values.map(\.wake)
    }
    for wake in due { wake.resume() }
  }

  func sleep(until end: Date) async throws {
    let id = UUID()
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { (wake: CheckedContinuation<Void, any Error>) in
        let due = state.withLock { state in
          if Task.isCancelled { return false }
          guard end > state.now else { return true }
          state.sleepers[id] = (end, wake)
          return false
        }
        if due {
          wake.resume()
        } else if Task.isCancelled {
          wake.resume(throwing: CancellationError())
        }
      }
    } onCancel: {
      let wake = state.withLock { $0.sleepers.removeValue(forKey: id)?.wake }
      wake?.resume(throwing: CancellationError())
    }
  }
}

/// A wake that counts the requests left with it.
@MainActor
final class FakeWake: ServerWake {
  private(set) var left: [ServerOrigin] = []

  func leave(for origin: ServerOrigin) { left.append(origin) }
}

/// The engine against a fake watcher, a fake link and the fake import server: a walk nobody
/// starts, the dives it keeps as they arrive, the bounded wait, the held time zone, and each
/// archive's upload applied at once, with the notification its answer makes.
@MainActor
struct DiveComputerEngineTests {
  private typealias F = DiveComputerFixtures

  private let root = FileManager.default.temporaryDirectory
    .appendingPathComponent("DiveComputerEngineTests-\(UUID().uuidString)", isDirectory: true)
  private let server: ImportServer
  private let route = SwitchedRoute()
  private let link = FakeDiveComputerLink()
  private let watcher = FakeDiveComputerWatcher()
  private let notifier = FakeNotifier()
  private let wake = FakeWake()

  init() throws {
    server = try ImportServer()
  }

  /// A session signed in as A, loaded unless `loaded` is false.
  private func session(loaded: Bool = true) async throws -> Session {
    let session = Session(
      transport: server,
      secrets: InMemorySecretStore([ImportServer.origin.description: "refresh"]),
      activeOrigin: InMemoryActiveOriginStore(ImportServer.origin),
      background: NoBackgroundExecution(), connectivity: route, applicationSupport: root,
      userAgent: ClientHarness.userAgent, accessToken: "live")
    if loaded { try await session.loadAccount() }
    return session
  }

  /// The engine over the phone's watch, launched with Bluetooth on; `clock`, where given, is the
  /// time instead of `now`.
  private func engine(
    _ session: Session, now: Date = DiveComputerFixtures.moment,
    clock: MovingClock? = nil,
    waitLimit: Duration = DiveComputerEngine.automaticWaitLimit,
    loadAccount: @escaping () async -> Void = {}, handOvers: URL? = nil
  ) -> DiveComputerEngine {
    let root = root
    let time: @Sendable () -> Date
    // A fixed time never turns: a sleep on it waits until its task is cancelled.
    let sleep: @Sendable (Date) async throws -> Void
    if let clock {
      time = { clock.now }
      sleep = { try await clock.sleep(until: $0) }
    } else {
      time = { now }
      sleep = { _ in try await Task.sleep(for: .seconds(24 * 60 * 60)) }
    }
    let watch = DiveComputerWatch(
      log: DiveComputerWatchLog(file: watchLog),
      pairings: { DiveComputerStore.pairings(applicationSupport: root) },
      makeWatcher: { [watcher] in watcher }, handOvers: handOvers, now: time)
    let link = link
    let engine = DiveComputerEngine(
      session: session, makeLink: { link }, generator: F.generator, watch: watch,
      notifier: notifier, wake: wake, loadAccount: loadAccount,
      workFolder: root.appendingPathComponent("Work", isDirectory: true), now: time,
      zone: F.helsinki, waitLimit: waitLimit, sleep: sleep)
    watch.launched()
    watcher.send(.state(.on, detail: "poweredOn"))
    engine.launched()
    return engine
  }

  private var watchLog: URL { root.appendingPathComponent("dive-computer-watch.log") }

  /// The watch log's lines, without their times.
  private func watchLines() -> [String] {
    let text = (try? String(contentsOf: watchLog, encoding: .utf8)) ?? ""
    return text.split(separator: "\n").map { String($0.split(separator: " ", maxSplits: 1)[1]) }
  }

  private func computers(_ session: Session) -> DiveComputerStore {
    DiveComputerStore(
      store: session.store, origin: ImportServer.origin, account: ImportServer.accountA)
  }

  private func downloads(_ session: Session) -> DownloadStore {
    DownloadStore(store: session.store, origin: ImportServer.origin, account: ImportServer.accountA)
  }

  /// Pairs the computer as one the account has answered *Which dives do you want to download?*
  /// for, so a connection walks it.
  private func pair(_ session: Session, _ identity: DiveComputerIdentity, at peripheral: UUID)
    throws
  {
    var record = DiveComputerRecord(identity: identity, peripheral: peripheral)
    record.answeredQuestion = true
    try computers(session).save(record)
  }

  private func until(_ condition: () -> Bool) async {
    for _ in 0..<100_000 where !condition() { await Task.yield() }
  }

  // MARK: - A walk nobody starts

  @Test func aConnectionWalksThePairedComputerAndItsDivesAreImportedAsTheyArrive() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, F.perdixDownload)]
    let engine = engine(session)
    _ = watcher.take()

    watcher.send(.connected(F.perdixFound.id))
    #expect(watcher.take() == [.disarm(F.perdixFound.id)])
    await engine.settled()

    #expect(link.opened.map(\.pairedOnly) == [true])
    #expect(link.opened.first?.computer.id == F.perdixFound.id)
    #expect(link.opened.first?.computer.family == .shearwaterPetrel)
    // The first dive goes while the walk runs, and the rest, inside the floor, at its end.
    #expect(server.atOnce.count == 2)
    #expect(
      server.atOnce.map(\.files)
        == Array(
          repeating: ["shearwater-perdix-3_D9772626_2026-10-25T0920.zip"], count: 2))
    #expect(Set(server.atOnce.compactMap(\.key)).count == 2)
    #expect(downloads(session).archives().isEmpty)
    #expect(engine.archives.isEmpty)
    #expect(downloads(session).walks().isEmpty)
    let record = try #require(
      computers(session).record(family: .shearwaterPetrel, serial: "D9772626"))
    #expect(record.fingerprint == F.fingerprint(3))
    // The fingerprint passes what was answered for before it moved; the last archive's dive,
    // answered after, is remembered until it next moves.
    #expect(
      downloads(session).delivered(record.id)
        == [DiveComputerArchive.diveUUID(F.perdix, fingerprint: F.fingerprint(2))])
    // One notice for the download, counting both imports' rows.
    #expect(notifier.posted.map(\.title) == ["2 new dives imported"])
    #expect(watcher.take() == [.arm(F.perdixFound.id, after: DiveComputerWatch.revisitDelay)])
  }

  @Test func eachAppliedImportHasTheListsOverTheAccountReadAgain() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, F.perdixDownload)]
    let list = PagedList(session: session) { client, page, itemsPerPage in
      try await client.dives(page: page, itemsPerPage: itemsPerPage)
    }
    await list.load()
    let reads = { server.routes.filter { $0 == "GET dives" }.count }
    #expect(reads() == 1)

    let engine = engine(session)
    watcher.send(.connected(F.perdixFound.id))
    await engine.settled()
    #expect(server.atOnce.count == 2)
    await until { reads() == 3 }
    #expect(reads() == 3)
  }

  @Test func aComputerThatAnswersAsOneNotPairedIsClosedUnread() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    // Another computer answers under the paired one's identifier.
    link.scripts = [FakeDiveComputerLink.script(F.ocean, F.oceanDownload)]
    let engine = engine(session)
    watcher.send(.connected(F.perdixFound.id))
    await engine.settled()

    #expect(link.opened.map(\.pairedOnly) == [true])
    #expect(computers(session).record(family: .suuntoNautic, serial: F.ocean.serial) == nil)
    #expect(downloads(session).archives().isEmpty)
    #expect(downloads(session).walks().isEmpty)
    #expect(server.atOnce.isEmpty)
    #expect(notifier.posted.isEmpty)
  }

  @Test func aConnectionInsideTheRevisitDelayOfAnEarlierProcesssWalkStartsNone() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, [])]
    let first = engine(session)
    watcher.send(.connected(F.perdixFound.id))
    await first.settled()
    #expect(link.downloads == 1)

    // A new process ten minutes later: its watch knows no visit, the walk's end on disk does.
    _ = watcher.take()
    let later = engine(session, now: F.moment.addingTimeInterval(600))
    _ = watcher.take()
    watcher.send(.connected(F.perdixFound.id))
    await later.settled()
    #expect(link.downloads == 1)
    #expect(watcher.take() == [.disarm(F.perdixFound.id)])

    // Past the delay, a connection walks again.
    let past = engine(session, now: F.moment.addingTimeInterval(1000))
    watcher.send(.connected(F.perdixFound.id))
    await past.settled()
    #expect(link.downloads == 2)
  }

  @Test func aWalkThatBreaksOffIsTriedAgainSoonerEachTimeLongerUntilOneCompletes() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    let unreachable: [DiveComputerDownloadEvent] = [.finished(.init(.unreachable))]
    link.scripts = [
      unreachable,
      FakeDiveComputerLink.script(F.perdix, [], end: .init(.failed(status: "DC_STATUS_NODEVICE"))),
      FakeDiveComputerLink.script(F.perdix, []),
      unreachable,
    ]
    let clock = MovingClock(F.moment)
    let engine = engine(session, clock: clock)
    func pass(_ seconds: TimeInterval) { clock.pass(seconds) }
    // A walk takes the connection from the watch, which asks again once it ends.
    func walked() async -> [FakeDiveComputerWatcher.Call] {
      _ = watcher.take()
      watcher.send(.connected(F.perdixFound.id))
      await engine.settled()
      return watcher.take()
    }
    func armed(after seconds: Int) -> [FakeDiveComputerWatcher.Call] {
      [.disarm(F.perdixFound.id), .arm(F.perdixFound.id, after: seconds)]
    }
    let perdix = "Shearwater Perdix 3 \(F.perdixFound.id.uuidString)"

    #expect(await walked() == armed(after: 60))
    #expect(link.downloads == 1)
    #expect(
      watchLines().suffix(2) == ["walk ended \(perdix): unreachable", "armed \(perdix) after 60 s"])

    // Inside the minute, a connection is closed and asked again after the same wait.
    pass(30)
    #expect(await walked() == [.disarm(F.perdixFound.id)])
    #expect(link.downloads == 1)
    #expect(watchLines().last == "closing \(perdix), the next request after 60 s")
    watcher.send(.disconnected(F.perdixFound.id, reason: nil))
    #expect(watcher.take() == [.arm(F.perdixFound.id, after: 60)])

    // A minute later it is walked, and breaking off again doubles the wait.
    pass(60)
    #expect(await walked() == armed(after: 120))
    #expect(link.downloads == 2)

    // A walk that completes restores the revisit delay.
    pass(120)
    #expect(await walked() == armed(after: DiveComputerWatch.revisitDelay))
    #expect(link.downloads == 3)

    // And the next break-off starts at a minute again.
    pass(Double(DiveComputerWatch.revisitDelay))
    #expect(await walked() == armed(after: 60))
    #expect(link.downloads == 4)
  }

  @Test func aWalkTheDiverStartedThatFailsKeepsTheRevisitDelay() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.scripts = [[.finished(.init(.unreachable))]]
    let engine = engine(session)
    _ = watcher.take()
    engine.start(F.perdixFound, choosing: false)
    await engine.settled()
    #expect(watcher.take().last == .arm(F.perdixFound.id, after: DiveComputerWatch.revisitDelay))
  }

  // MARK: - A lost link

  /// Waits for the fake's hold after the lost link, however many turns that takes, since a release
  /// sent before it would reach nothing; then until the engine has taken the lost link in.
  private func heldLost(_ walk: DiveComputerWalk) async {
    await link.untilHeld()
    await until { walk.linkLost }
  }

  /// A Perdix whose *Download automatically* is off, so only a hand-over arms it.
  private func pairUnwatched(_ session: Session) throws {
    var record = DiveComputerRecord(identity: F.perdix, peripheral: F.perdixFound.id)
    record.downloadsAutomatically = false
    record.answeredQuestion = true
    try computers(session).save(record)
  }

  /// The diver's Perdix walk, dropping the link after its first dive and held there until the
  /// return.
  private func lostAfterTheFirstDive() {
    link.scripts = [
      [
        .identified(F.perdix), .listing(.init(dives: 2, newDives: 2)),
        .dive(F.perdixDownload[0]), .linkLost, .linkBack, .dive(F.perdixDownload[1]),
        .finished(.init(.complete)),
      ]
    ]
    link.holdBefore = 4
  }

  @Test func inFrontTheLinkReopensTheComputerItselfAndTheWalkCarriesOn() async throws {
    let session = try await session()
    try pairUnwatched(session)
    lostAfterTheFirstDive()
    let engine = engine(session)
    _ = watcher.take()
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    await heldLost(walk)
    #expect(link.opened.map(\.waitsForLink) == [true])
    #expect(watcher.take() == [])
    #expect(link.returns == 0)

    link.release()
    await engine.settled()
    #expect(!walk.linkLost)
    #expect(walk.outcome?.kind == .kept)
    #expect(walk.divesDownloaded == 2)
  }

  @Test func aWalkNobodyStartedDoesNotWaitForALostLink() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, F.perdixDownload)]
    let engine = engine(session)
    watcher.send(.connected(F.perdixFound.id))
    await engine.settled()
    #expect(link.opened.map(\.waitsForLink) == [false])
  }

  @Test func behindTheWalkIsHandedToTheWatchWhateverTheSwitchAndItsConnectionReopens()
    async throws
  {
    let session = try await session()
    try pairUnwatched(session)
    lostAfterTheFirstDive()
    let engine = engine(session)
    _ = watcher.take()
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    await heldLost(walk)

    engine.foregroundChanged(false)
    #expect(link.foregrounds.last == false)
    // Nothing was watched, so the hand-over makes the central.
    #expect(watcher.take() == [.start])
    watcher.send(.state(.on, detail: "poweredOn"))
    #expect(watcher.take() == [.arm(F.perdixFound.id, after: 0)])
    #expect(watchLines().contains { $0.hasPrefix("handed over Shearwater Perdix 3") })

    // iOS connects the computer: the walk reopens it, the watch's connection closed.
    watcher.send(.connected(F.perdixFound.id))
    #expect(link.returns == 1)
    #expect(watcher.take() == [.disarm(F.perdixFound.id)])
    link.release()
    await engine.settled()
    #expect(walk.outcome?.kind == .kept)
    #expect(walk.divesDownloaded == 2)
    #expect(notifier.posted.count == 1)
    // The hand-over was one request: the switch being off, nothing is armed after the walk.
    #expect(watcher.take() == [])
  }

  @Test func backInFrontBeforeTheComputerReturnsTheRequestIsWithdrawn() async throws {
    let session = try await session()
    try pairUnwatched(session)
    lostAfterTheFirstDive()
    let engine = engine(session)
    _ = watcher.take()
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    await heldLost(walk)
    engine.foregroundChanged(false)
    watcher.send(.state(.on, detail: "poweredOn"))
    #expect(watcher.take() == [.start, .arm(F.perdixFound.id, after: 0)])

    engine.foregroundChanged(true)
    #expect(link.foregrounds.last == true)
    #expect(watcher.take() == [.disarm(F.perdixFound.id)])
    #expect(watchLines().contains { $0.hasPrefix("taken back Shearwater Perdix 3") })
    link.release()
    await engine.settled()
    #expect(link.returns == 0)
    #expect(walk.outcome?.kind == .kept)
  }

  @Test func aCancelDuringTheWaitKeepsTheDivesDownloaded() async throws {
    let session = try await session()
    try pairUnwatched(session)
    link.scripts = [
      [
        .identified(F.perdix), .listing(.init(dives: 2, newDives: 2)),
        .dive(F.perdixDownload[0]), .linkLost, .finished(.init(.complete)),
      ]
    ]
    link.holdBefore = 4
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    await heldLost(walk)
    engine.foregroundChanged(false)
    watcher.send(.state(.on, detail: "poweredOn"))
    #expect(watcher.take().last == .arm(F.perdixFound.id, after: 0))

    engine.cancel(walk)
    await engine.settled()
    #expect(walk.outcome?.sentence == "The download was cancelled. 1 dive downloaded.")
    #expect(server.atOnce.count == 1)
    // The walk's end ends the hand-over with it.
    #expect(watcher.take() == [.disarm(F.perdixFound.id)])
  }

  @Test func aHandOverOutlivesTheProcessAndItsConnectionWalksWhateverTheWait() async throws {
    let session = try await session()
    try pairUnwatched(session)
    lostAfterTheFirstDive()
    let handOvers = root.appendingPathComponent("dive-computer-hand-overs.json")
    let first = engine(session, handOvers: handOvers)
    let walk = try #require(first.start(F.perdixFound, choosing: false))
    await heldLost(walk)
    first.foregroundChanged(false)
    watcher.send(.state(.on, detail: "poweredOn"))
    #expect(watcher.take().last == .arm(F.perdixFound.id, after: 0))
    // The process ends here, mid-walk; an earlier walk ended a minute ago.
    WalkEnds(applicationSupport: root).ended(
      DiveComputerRecord(identity: F.perdix).id, at: F.moment.addingTimeInterval(-60),
      brokeOff: false)

    let next = FakeDiveComputerWatcher()
    let watch = DiveComputerWatch(
      log: DiveComputerWatchLog(file: watchLog),
      pairings: { [root] in DiveComputerStore.pairings(applicationSupport: root) },
      makeWatcher: { next }, handOvers: handOvers, now: { F.moment })
    let later = FakeDiveComputerLink()
    later.scripts = [FakeDiveComputerLink.script(F.perdix, [F.perdixDownload[1]])]
    let engine = DiveComputerEngine(
      session: session, makeLink: { later }, generator: F.generator, watch: watch,
      notifier: notifier, wake: wake,
      workFolder: root.appendingPathComponent("Work", isDirectory: true), now: { F.moment },
      zone: F.helsinki)
    watch.launched()
    next.send(.restored(F.perdixFound.id, .pending))
    next.send(.state(.on, detail: "poweredOn"))
    engine.launched()
    // The restored request is kept, though the computer is not watched.
    #expect(next.take() == [.start])

    next.send(.connected(F.perdixFound.id))
    await engine.settled()
    #expect(later.opened.map(\.pairedOnly) == [true])
    // Taken once: nothing is armed again for a computer whose switch is off.
    #expect(next.take() == [.disarm(F.perdixFound.id)])
    link.release()
    await first.settled()
  }

  @Test func theRowOfBreakOffsIsKeptForTheNextProcess() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.scripts = [[.finished(.init(.unreachable))], FakeDiveComputerLink.script(F.perdix, [])]
    let first = engine(session)
    watcher.send(.connected(F.perdixFound.id))
    await first.settled()
    #expect(link.downloads == 1)

    // A process half a minute later refuses; one a minute after the break-off walks.
    let soon = engine(session, now: F.moment.addingTimeInterval(30))
    _ = watcher.take()
    watcher.send(.connected(F.perdixFound.id))
    await soon.settled()
    #expect(link.downloads == 1)
    #expect(watcher.take() == [.disarm(F.perdixFound.id)])
    let later = engine(session, now: F.moment.addingTimeInterval(61))
    watcher.send(.connected(F.perdixFound.id))
    await later.settled()
    #expect(link.downloads == 2)
  }

  @Test func aWalkEndAnEarlierBuildWroteWaitsTheRevisitDelay() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, [])]
    let file = root.appendingPathComponent("dive-computer-walks.json")
    let id = DiveComputerRecord(identity: F.perdix).id
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try JSONEncoder().encode([id: F.moment]).write(to: file)

    let inside = engine(session, now: F.moment.addingTimeInterval(600))
    watcher.send(.connected(F.perdixFound.id))
    await inside.settled()
    #expect(link.downloads == 0)
    let past = engine(session, now: F.moment.addingTimeInterval(1000))
    watcher.send(.connected(F.perdixFound.id))
    await past.settled()
    #expect(link.downloads == 1)
  }

  @Test func oneWalkAtATimeAndATapEndsTheWalkNobodyStarted() async throws {
    let session = try await session()
    route.isRouteAvailable = false
    try pair(session, F.perdix, at: F.perdixFound.id)
    try pair(session, F.ocean, at: F.oceanFound.id)
    link.scripts = [
      FakeDiveComputerLink.script(F.perdix, F.perdixDownload),
      FakeDiveComputerLink.script(F.ocean, F.oceanDownload, zone: F.helsinki),
    ]
    link.holdBeforeEnd = true
    let engine = engine(session)
    watcher.send(.connected(F.perdixFound.id))
    await link.untilHeld()
    // A second connection waits its turn.
    watcher.send(.connected(F.oceanFound.id))
    #expect(link.downloads == 1)

    // The diver's tap on the Ocean ends the Perdix's walk with what it kept, and goes first.
    let tapped = try #require(engine.start(F.oceanFound, choosing: false))
    link.holdBeforeEnd = false
    await engine.settled()
    #expect(link.opened.map(\.computer.id) == [F.perdixFound.id, F.oceanFound.id])
    #expect(link.opened.map(\.pairedOnly) == [true, false])
    #expect(tapped.outcome?.kind == .kept)
    #expect(
      Set(downloads(session).archives().map(\.record))
        == Set(
          [F.perdix, F.ocean].map {
            DiveComputerRecord(identity: $0).id
          }))
    // The Perdix's walk did not complete, so its fingerprint stays where it was.
    #expect(
      computers(session).record(family: .shearwaterPetrel, serial: "D9772626")?.fingerprint == nil)
  }

  @Test func aWalkNobodyWatchesEndsAfterTheWaitWithWhatItKept() async throws {
    let session = try await session()
    route.isRouteAvailable = false
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, F.perdixDownload)]
    link.holdBeforeEnd = true
    let engine = engine(session, waitLimit: .milliseconds(50))
    watcher.send(.connected(F.perdixFound.id))
    await engine.settled()

    #expect(link.cancelled)
    #expect(downloads(session).archives().map(\.summary.dives) == [2])
    #expect(
      computers(session).record(family: .shearwaterPetrel, serial: "D9772626")?.fingerprint == nil)
  }

  @Test func eachDiveIsOnDiskAsItArrivesAndTheNextLaunchMakesThemAnArchive() async throws {
    let session = try await session()
    route.isRouteAvailable = false
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, F.perdixDownload)]
    link.holdBeforeEnd = true
    let engine = engine(session)
    var kept = 0
    engine.diveKept = { kept += 1 }
    watcher.send(.connected(F.perdixFound.id))
    await link.untilHeld()
    await until { kept == 3 }
    let walk = try #require(downloads(session).walks().first)
    #expect(walk.dives.count == 3)
    #expect(downloads(session).dives(of: walk) == F.perdixDownload)
    #expect(downloads(session).archives().isEmpty)

    // The process ends here; the next launch finds the walk and makes its archive.
    let next = DiveComputerEngine(
      session: session, makeLink: { FakeDiveComputerLink() }, generator: F.generator,
      workFolder: root.appendingPathComponent("Next", isDirectory: true), now: { F.moment },
      zone: F.helsinki)
    next.launched()
    #expect(downloads(session).walks().isEmpty)
    let archive = try #require(downloads(session).archives().first)
    #expect(archive.summary.dives == 2)
    #expect(archive.record == DiveComputerRecord(identity: F.perdix).id)
    // Its dives are ones the next walk does not take again.
    #expect(downloads(session).waitingDives(marked: false).count == 2)
    #expect(downloads(session).waitingDives().count == 2)
    #expect(
      OutboxStore.summary(store: session.store, origin: ImportServer.origin).downloads == 2)
    link.release()
    await engine.settled()
  }

  @Test func aDiveTheServerAnsweredForIsNotDownloadedAgainButChoosingListsIt() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.scripts = [
      FakeDiveComputerLink.script(F.perdix, F.perdixDownload, end: .init(.cancelled)),
      FakeDiveComputerLink.script(F.perdix, []),
    ]
    let engine = engine(session)
    watcher.send(.connected(F.perdixFound.id))
    await engine.settled()
    #expect(server.atOnce.count == 2)
    #expect(downloads(session).archives().isEmpty)

    let next = engine.start(F.perdixFound, choosing: false)
    await engine.settled()
    #expect(next?.outcome != nil)
    let notAgain = try #require(link.waitingTests.last)
    #expect(notAgain(F.perdix, F.fingerprint(3)))
    #expect(notAgain(F.perdix, F.fingerprint(2)))

    engine.start(F.perdixFound, choosing: true)
    await engine.settled()
    let all = try #require(link.waitingTests.last)
    #expect(!all(F.perdix, F.fingerprint(3)))
  }

  // MARK: - While the walk runs

  /// `count` of the Perdix's dives, newest first, each read as its newest and told apart by its
  /// bytes, *perdix dive 0* first.
  private func perdixDives(_ count: Int) -> [DownloadedDive] {
    (0..<count).map { index in
      DownloadedDive(
        identity: F.perdix, fingerprint: F.fingerprint(UInt8(0x40 - index)),
        bytes: Data("perdix dive \(index)".utf8), reading: .dive(F.perdixDive))
    }
  }

  /// The dives' bytes each upload applied at once carried, as text, in the archive's order.
  private func sentDives() throws -> [[String]] {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return try server.atOnce.map { sent in
      let url = root.appendingPathComponent("sent-\(UUID().uuidString).zip")
      try #require(sent.bytes.first).write(to: url)
      let reader = try ZipReader(url)
      return try reader.entries.filter { $0.name.hasPrefix(DiveComputerArchive.filesFolder) }
        .map { String(decoding: try reader.read($0), as: UTF8.self) }
    }
  }

  /// The fake's index of dive `index` in a script of
  /// ``FakeDiveComputerLink/script(_:_:end:zone:)``.
  private func scripted(_ index: Int) -> Int { index + 2 }

  /// Lets the walk held before one event go on to the hold before `next`, or to its end.
  private func step(to next: Int?) async {
    await link.untilHeld()
    link.holdBefore = next
    link.release()
  }

  @Test func aWalkOfSlowDivesSendsEachAloneInOrderBeforeItEnds() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, perdixDives(3))]
    link.holdBefore = scripted(1)
    let clock = MovingClock(F.moment)
    let engine = engine(session, clock: clock)
    watcher.send(.connected(F.perdixFound.id))
    for sent in 1...3 {
      await until { server.atOnce.count == sent && !engine.isUploading }
      #expect(server.atOnce.count == sent)
      #expect(engine.walk != nil)
      #expect(notifier.posted.isEmpty)
      // A Suunto's dive takes minutes to read.
      clock.pass(150)
      await step(to: sent < 3 ? scripted(sent + 1) : nil)
    }
    await engine.settled()
    #expect(server.atOnce.count == 3)
    #expect(Set(server.atOnce.compactMap(\.key)).count == 3)
    #expect(try sentDives() == [["perdix dive 0"], ["perdix dive 1"], ["perdix dive 2"]])
    #expect(downloads(session).archives().isEmpty)
    #expect(downloads(session).walks().isEmpty)
    #expect(notifier.posted.map(\.title) == ["3 new dives imported"])
    #expect(notifier.posted.first?.target == .diveComputers)
  }

  @Test func aWalkOfFastDivesSendsTheFirstAloneAndTheRestNoCloserThanTheFloor() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, perdixDives(5))]
    link.holdBefore = scripted(1)
    let clock = MovingClock(F.moment)
    let began = Mutex<[TimeInterval]>([])
    server.answerAtOnce { _ in
      began.withLock { $0.append(clock.now.timeIntervalSince(F.moment)) }
      return nil
    }
    let engine = engine(session, clock: clock)
    watcher.send(.connected(F.perdixFound.id))
    await until { server.atOnce.count == 1 && !engine.isUploading }

    // A dive every ten seconds: the second and third wait for the floor's turn, which sends them
    // with no dive arriving.
    clock.pass(10)
    await step(to: scripted(2))
    await until { clock.sleeping == 1 }
    clock.pass(10)
    await step(to: scripted(3))
    await until { engine.walk?.divesDownloaded == 3 }
    #expect(server.atOnce.count == 1)
    clock.pass(10)
    await until { server.atOnce.count == 2 && !engine.isUploading }

    // The fourth and fifth arrive inside the next floor, and go at the walk's end.
    await step(to: scripted(4))
    clock.pass(10)
    await step(to: scripted(5))
    await until { engine.walk?.divesDownloaded == 5 }
    #expect(server.atOnce.count == 2)
    #expect(notifier.posted.isEmpty)
    clock.pass(5)
    await step(to: nil)
    await engine.settled()

    #expect(began.withLock { $0 } == [0, 30, 45])
    #expect(
      try sentDives() == [
        ["perdix dive 0"], ["perdix dive 1", "perdix dive 2"], ["perdix dive 3", "perdix dive 4"],
      ])
    #expect(notifier.posted.map(\.title) == ["3 new dives imported"])
  }

  @Test func theServerSeesNoTwoUploadsAtOnce() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, perdixDives(3))]
    link.holdBefore = scripted(1)
    let clock = MovingClock(F.moment)
    let gate = Mutex(true)
    let answering = Mutex((now: 0, most: 0))
    server.answerAtOnce { _ in
      answering.withLock {
        $0.now += 1
        $0.most = max($0.most, $0.now)
      }
      while gate.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(2)) }
      answering.withLock { $0.now -= 1 }
      return nil
    }
    let engine = engine(session, clock: clock)
    watcher.send(.connected(F.perdixFound.id))
    await until { server.atOnce.count == 1 }

    // Past the floor, with the first unanswered: a dive and every other occasion wait for it.
    clock.pass(40)
    await step(to: scripted(2))
    await until { engine.walk?.divesDownloaded == 2 }
    engine.upload()
    engine.accountLoaded()
    clock.pass(40)
    for _ in 0..<1000 { await Task.yield() }
    #expect(server.atOnce.count == 1)

    gate.withLock { $0 = false }
    await until { !engine.isUploading }
    await step(to: nil)
    await engine.settled()
    #expect(answering.withLock { $0.most } == 1)
    #expect(try sentDives().flatMap { $0 } == ["perdix dive 0", "perdix dive 1", "perdix dive 2"])
  }

  @Test func aDiveTheTimeZoneQuestionWaitsForIsInNoneOfThem() async throws {
    let session = try await session()
    try pair(session, F.ocean, at: F.oceanFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.ocean, F.oceanDownload, zone: F.helsinki)]
    // Half a day after the newer dive, a day and a half after the older.
    let engine = engine(session, now: F.moment.addingTimeInterval(30 * 60 * 60))
    watcher.send(.connected(F.oceanFound.id))
    await engine.settled()
    #expect(try sentDives() == [["ocean after"]])
    #expect(engine.held.map(\.dives) == [1])
    #expect(downloads(session).archives().isEmpty)
  }

  @Test func aBudgetSpentKeepsTheArchiveAndWhatArrivesMeanwhileIsTheOneAfterIt() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, perdixDives(4))]
    link.holdBefore = scripted(1)
    server.answerAtOnce { index in
      index == 0 ? .json(#"{"detail":"Too many imports"}"#, status: 429) : nil
    }
    let clock = MovingClock(F.moment)
    let engine = engine(session, clock: clock)
    watcher.send(.connected(F.perdixFound.id))
    await until { server.atOnce.count == 1 && !engine.isUploading }
    #expect(engine.archives.count == 1)

    clock.pass(10)
    await step(to: scripted(2))
    await until { engine.walk?.divesDownloaded == 2 }
    clock.pass(10)
    await step(to: scripted(3))
    await until { engine.walk?.divesDownloaded == 3 }
    // The floor's turn sends the refused archive again, and cuts nothing while it waits.
    clock.pass(10)
    await until { server.atOnce.count == 2 && !engine.isUploading }
    #expect(engine.archives.isEmpty)
    clock.pass(10)
    await step(to: scripted(4))
    await until { engine.walk?.divesDownloaded == 4 }
    #expect(server.atOnce.count == 2)
    await step(to: nil)
    await engine.settled()

    let keys = server.atOnce.map(\.key)
    #expect(keys.count == 3)
    #expect(keys[0] == keys[1])
    #expect(keys[2] != keys[0])
    #expect(
      try sentDives() == [
        ["perdix dive 0"], ["perdix dive 0"], ["perdix dive 1", "perdix dive 2", "perdix dive 3"],
      ])
    #expect(notifier.posted.map(\.title) == ["2 new dives imported"])
  }

  @Test func aLostAnswerIsSentAgainUnderTheKeyAndReadsTheFirstImport() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, perdixDives(2))]
    link.holdBefore = scripted(1)
    server.loseAnswers(at: [0])
    let clock = MovingClock(F.moment)
    let engine = engine(session, clock: clock)
    watcher.send(.connected(F.perdixFound.id))
    await until { server.atOnce.count == 1 && !engine.isUploading }
    #expect(engine.archives.count == 1)

    clock.pass(10)
    await step(to: nil)
    await engine.settled()
    let keys = server.atOnce.map(\.key)
    #expect(keys.count == 3)
    #expect(keys[0] == keys[1])
    #expect(try sentDives() == [["perdix dive 0"], ["perdix dive 0"], ["perdix dive 1"]])
    #expect(engine.archives.isEmpty)
    // The repeat answered the first import's rows, which count once.
    #expect(notifier.posted.map(\.title) == ["2 new dives imported"])
  }

  @Test func offlineFromMidWalkTheDiverHearsOfTheDownloadOnceEachWay() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, perdixDives(3))]
    link.holdBefore = scripted(1)
    let clock = MovingClock(F.moment)
    let engine = engine(session, clock: clock)
    watcher.send(.connected(F.perdixFound.id))
    await until { server.atOnce.count == 1 && !engine.isUploading }

    route.isRouteAvailable = false
    clock.pass(60)
    await step(to: scripted(2))
    await until { engine.walk?.divesDownloaded == 2 }
    clock.pass(60)
    await step(to: nil)
    await engine.settled()
    #expect(server.atOnce.count == 1)
    #expect(notifier.posted.map(\.title) == ["2 dives downloaded"])

    route.isRouteAvailable = true
    engine.upload()
    await engine.settled()
    #expect(try sentDives() == [["perdix dive 0"], ["perdix dive 1", "perdix dive 2"]])
    #expect(notifier.posted.map(\.title) == ["2 dives downloaded", "2 new dives imported"])
  }

  /// A new process over the same folders, launched: what it recovers, and what it then sends.
  private func nextProcess(_ session: Session) async -> DiveComputerEngine {
    let next = DiveComputerEngine(
      session: session, makeLink: { FakeDiveComputerLink() }, generator: F.generator,
      notifier: notifier, workFolder: root.appendingPathComponent("Next", isDirectory: true),
      now: { F.moment }, zone: F.helsinki)
    next.launched()
    await next.settled()
    return next
  }

  @Test func aDiveAnsweredBeforeTheProcessEndedIsNotSentAgain() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, perdixDives(3))]
    link.holdBefore = scripted(2)
    let engine = engine(session)
    var kept = 0
    engine.diveKept = { kept += 1 }
    watcher.send(.connected(F.perdixFound.id))
    // The first is answered; the second, inside the floor, is kept with the walk.
    await until { kept == 2 && server.atOnce.count == 1 && !engine.isUploading }
    #expect(downloads(session).walks().map(\.dives.count) == [1])

    // The process ends here.
    _ = await nextProcess(session)
    #expect(try sentDives() == [["perdix dive 0"], ["perdix dive 1"]])
    #expect(downloads(session).archives().isEmpty)
    #expect(downloads(session).walks().isEmpty)
    link.release()
    await engine.settled()
  }

  @Test func aProcessEndedBetweenAnArchiveAndTheWalkLeavesEachDiveInOneArchive() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    let dives = perdixDives(3)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, dives)]
    link.holdBefore = scripted(2)
    server.answerAtOnce { index in
      index == 0 ? .json(#"{"detail":"Server error"}"#, status: 503) : nil
    }
    let engine = engine(session)
    var kept = 0
    engine.diveKept = { kept += 1 }
    watcher.send(.connected(F.perdixFound.id))
    await until { kept == 2 && server.atOnce.count == 1 && !engine.isUploading }
    let first = try #require(downloads(session).archives().first)
    #expect(first.part == 0)

    // The process ended after the first archive was kept and before the walk let its dive go.
    var walk = try #require(downloads(session).walks().first)
    let again = KeptDive(dives[0], file: "again.bin")
    try again.write(dives[0], into: downloads(session).folder(of: walk.id))
    walk.dives.insert(again, at: 0)
    try downloads(session).save(walk)

    let next = await nextProcess(session)
    #expect(next.archives.isEmpty)
    #expect(downloads(session).walks().isEmpty)
    // The archive that waited goes first, under its key, and the walk's last after it.
    let keys = server.atOnce.map(\.key)
    #expect(keys.count == 3)
    #expect(keys[1] == first.key.uuidString.lowercased())
    #expect(try sentDives() == [["perdix dive 0"], ["perdix dive 0"], ["perdix dive 1"]])
    link.release()
    await engine.settled()
  }

  // MARK: - The time zone

  @Test func aWalkNobodyWatchesHoldsTheDivesThatNeedAZoneAndTheScreenAsks() async throws {
    let session = try await session()
    route.isRouteAvailable = false
    try pair(session, F.ocean, at: F.oceanFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.ocean, F.oceanDownload)]
    let engine = engine(session)
    watcher.send(.connected(F.oceanFound.id))
    await engine.settled()

    #expect(downloads(session).archives().isEmpty)
    #expect(engine.held.map(\.dives) == [2])
    #expect(engine.held.first?.computer == "Suunto Ocean")
    #expect(notifier.posted.map(\.title) == ["Choose a time zone to import 2 dives"])
    #expect(
      notifier.posted.first?.body
        == "Downloaded from Suunto Ocean. Tap to choose the time zone and import them.")
    #expect(notifier.posted.first?.target == .diveComputers)
    // The fingerprint moves: the dives are kept on the phone.
    #expect(
      computers(session).record(family: .suuntoNautic, serial: F.ocean.serial)?.fingerprint
        == F.oceanDownload.first?.fingerprint)

    let model = DiveComputerModel(engine: engine, zone: F.helsinki)
    #expect(model.phase == .askingTimeZone)
    #expect(model.suggestedZone == F.helsinki)
    model.answerTimeZone(try #require(TimeZone(identifier: "Asia/Tokyo")))
    await engine.settled()
    #expect(engine.held.isEmpty)
    let archive = try #require(downloads(session).archives().first)
    let reader = try ZipReader(downloads(session).url(for: archive))
    let entry = try #require(reader.entries.first { $0.name == "logbook.divejson" })
    let json = try #require(ArchiveJSON.parse(try reader.read(entry)))
    #expect(
      json["dives"]?.arrayValue?.map { $0["started_at"]?.stringValue } == [
        "2026-10-26T19:00:00+09:00", "2026-10-24T19:00:00+09:00",
      ])
    #expect(model.phase != .askingTimeZone)
  }

  @Test func answeringTheHeldDivesLeavesTheScreenScanning() async throws {
    let session = try await session()
    route.isRouteAvailable = false
    try pair(session, F.ocean, at: F.oceanFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.ocean, F.oceanDownload)]
    link.found = [F.oceanFound]
    let engine = engine(session)
    watcher.send(.connected(F.oceanFound.id))
    await engine.settled()

    let model = DiveComputerModel(engine: engine, zone: F.helsinki)
    model.pair()
    await model.watch()
    #expect(model.phase == .askingTimeZone)
    model.answerTimeZone(try #require(TimeZone(identifier: "Asia/Tokyo")))
    #expect(model.phase == .scanning)
    await until { !model.rows.isEmpty }
    #expect(model.rows.map(\.computer) == [F.oceanFound])
    await engine.settled()
  }

  @Test func theNextLaunchAsksForTheZoneOfTheDivesAnEndedWalkHeld() async throws {
    let session = try await session()
    route.isRouteAvailable = false
    try pair(session, F.ocean, at: F.oceanFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.ocean, F.oceanDownload)]
    link.holdBeforeEnd = true
    let engine = engine(session)
    var kept = 0
    engine.diveKept = { kept += 1 }
    watcher.send(.connected(F.oceanFound.id))
    await until { kept == 2 }

    // The process ends here; the next one holds the dives and asks, once.
    let next = DiveComputerEngine(
      session: session, makeLink: { FakeDiveComputerLink() }, generator: F.generator,
      notifier: notifier, workFolder: root.appendingPathComponent("Next", isDirectory: true),
      now: { F.moment }, zone: F.helsinki)
    next.launched()
    #expect(next.held.map(\.dives) == [2])
    #expect(notifier.posted.map(\.title) == ["Choose a time zone to import 2 dives"])
    next.launched()
    #expect(notifier.posted.count == 1)
    link.release()
    await engine.settled()
  }

  @Test func heldDivesAreAnsweredOnceAndKeptWhereTheirArchiveCannotBe() async throws {
    let session = try await session()
    route.isRouteAvailable = false
    try pair(session, F.ocean, at: F.oceanFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.ocean, F.oceanDownload)]
    let engine = engine(session)
    watcher.send(.connected(F.oceanFound.id))
    await engine.settled()
    let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))

    // An archive that cannot be kept leaves the held dives, their only copy, where they were.
    let archives = downloads(session).root.appendingPathComponent("Archives")
    try Data().write(to: archives)
    engine.answerHeld(tokyo)
    #expect(engine.held.isEmpty)
    await engine.settled()
    #expect(engine.held.map(\.dives) == [2])
    #expect(downloads(session).walks().map(\.dives.count) == [2])

    // Answered twice before the first is written, one archive is.
    try FileManager.default.removeItem(at: archives)
    engine.answerHeld(tokyo)
    engine.answerHeld(tokyo)
    await engine.settled()
    #expect(downloads(session).archives().count == 1)
    #expect(downloads(session).walks().isEmpty)
    #expect(engine.held.isEmpty)
  }

  @Test func heldDivesWhoseBytesAreGoneLeaveWithTheAnswer() async throws {
    let session = try await session()
    route.isRouteAvailable = false
    try pair(session, F.ocean, at: F.oceanFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.ocean, F.oceanDownload)]
    let engine = engine(session)
    watcher.send(.connected(F.oceanFound.id))
    await engine.settled()
    let walk = try #require(downloads(session).walks().first)
    try FileManager.default.removeItem(at: downloads(session).folder(of: walk.id))

    engine.answerHeld(try #require(TimeZone(identifier: "Asia/Tokyo")))
    await engine.settled()
    #expect(engine.held.isEmpty)
    #expect(downloads(session).walks().isEmpty)
    #expect(downloads(session).archives().isEmpty)
  }

  @Test func heldDivesThatNeverReachedTheDiskLeaveTheFingerprintWhereItWas() async throws {
    let session = try await session()
    route.isRouteAvailable = false
    try pair(session, F.ocean, at: F.oceanFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.ocean, F.oceanDownload)]
    // A file where the walks' folder goes: nothing a walk keeps can be written.
    let walks = downloads(session).root.appendingPathComponent("Walks")
    try FileManager.default.createDirectory(
      at: walks.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: walks)
    let engine = engine(session)
    watcher.send(.connected(F.oceanFound.id))
    await engine.settled()

    #expect(engine.held.isEmpty)
    #expect(
      computers(session).record(family: .suuntoNautic, serial: F.ocean.serial)?.fingerprint
        == nil)
  }

  @Test func theDivesUnderADayOldGoOnWithTheWatchsZoneAndTheOlderWait() async throws {
    let session = try await session()
    route.isRouteAvailable = false
    try pair(session, F.ocean, at: F.oceanFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.ocean, F.oceanDownload, zone: F.helsinki)]
    // A day and a half after the older dive, half a day after the newer.
    let engine = engine(session, now: F.moment.addingTimeInterval(30 * 60 * 60))
    watcher.send(.connected(F.oceanFound.id))
    await engine.settled()
    #expect(downloads(session).archives().map(\.summary.dives) == [1])
    #expect(engine.held.map(\.dives) == [1])
  }

  // MARK: - The upload

  /// A walk of the Perdix; `dives`, one by default, so it makes one archive with a route.
  private func walked(
    _ session: Session, route available: Bool = true,
    dives: [DownloadedDive] = [DiveComputerFixtures.perdixDownload[0]]
  ) async throws -> DiveComputerEngine {
    route.isRouteAvailable = available
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, dives)]
    let engine = engine(session)
    watcher.send(.connected(F.perdixFound.id))
    await engine.settled()
    return engine
  }

  @Test func withNoRouteTheDivesWaitTheDiverIsToldOnceAndIOSIsLeftAWake() async throws {
    let session = try await session()
    let engine = try await walked(session, route: false, dives: F.perdixDownload)
    #expect(server.atOnce.isEmpty)
    #expect(engine.archives.count == 1)
    #expect(notifier.posted.map(\.title) == ["2 dives downloaded"])
    #expect(
      notifier.posted.first?.body
        == "No internet. The dives from Shearwater Perdix 3 will be imported when the phone is"
        + " online again.")
    #expect(wake.left == [ImportServer.origin])

    engine.upload()
    await engine.settled()
    #expect(notifier.posted.count == 1)

    route.isRouteAvailable = true
    engine.upload()
    await engine.settled()
    #expect(server.atOnce.count == 1)
    #expect(engine.archives.isEmpty)
    #expect(notifier.posted.map(\.title) == ["2 dives downloaded", "1 new dive imported"])
  }

  @Test func offlineInAProcessThatHasNotLoadedTheAccountTheDiverIsToldAndIOSLeftAWake()
    async throws
  {
    // An earlier load left the pointer; this process has not loaded the account.
    _ = try await session()
    let fresh = try await session(loaded: false)
    route.isRouteAvailable = false
    try pair(fresh, F.perdix, at: F.perdixFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, F.perdixDownload)]
    var loads = 0
    let engine = engine(fresh) { loads += 1 }
    watcher.send(.connected(F.perdixFound.id))
    await engine.settled()
    #expect(engine.archives.map(\.receivedBeforeAccountKnown) == [true])
    #expect(notifier.posted.map(\.title) == ["2 dives downloaded"])
    #expect(wake.left == [ImportServer.origin])
    #expect(loads == 0)
  }

  @Test func aServerThatDoesNotAnswerOverARouteLeavesNoWake() async throws {
    let session = try await session()
    server.answerAtOnce { _ in throw URLError(.cannotConnectToHost) }
    let engine = try await walked(session)
    #expect(engine.archives.count == 1)
    #expect(engine.archives.first?.refusal == nil)
    #expect(notifier.posted.isEmpty)
    #expect(wake.left.isEmpty)
  }

  @Test func withNothingWaitingNoWakeIsLeft() async throws {
    let session = try await session()
    route.isRouteAvailable = false
    let engine = engine(session)
    engine.upload()
    await engine.settled()
    #expect(wake.left.isEmpty)
  }

  @Test func aWalkNobodyStartedStopsTheScreensScanUntilItEnds() async throws {
    let session = try await session()
    route.isRouteAvailable = false
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.found = [F.perdixFound]
    link.scripts = [FakeDiveComputerLink.script(F.perdix, F.perdixDownload)]
    link.holdBeforeEnd = true
    let engine = engine(session)
    let model = DiveComputerModel(engine: engine, zone: F.helsinki)
    model.pair()
    await model.watch()
    #expect(model.phase == .scanning)

    watcher.send(.connected(F.perdixFound.id))
    await link.untilHeld()
    // The screen shows the walk where the scan was.
    #expect(model.phase == .downloading)
    link.release()
    await engine.settled()
    #expect(model.phase == .scanning)
  }

  @Test func walksQueuedOneAfterAnotherResumeTheScanOnceBothEnd() async throws {
    let session = try await session()
    route.isRouteAvailable = false
    try pair(session, F.perdix, at: F.perdixFound.id)
    try pair(session, F.ocean, at: F.oceanFound.id)
    link.found = [F.perdixFound]
    link.scripts = [
      FakeDiveComputerLink.script(F.perdix, F.perdixDownload),
      FakeDiveComputerLink.script(F.ocean, F.oceanDownload, zone: F.helsinki),
    ]
    link.holdBeforeEnd = true
    let engine = engine(session)
    let model = DiveComputerModel(engine: engine, zone: F.helsinki)
    model.pair()
    await model.watch()
    #expect(link.scans == 1)

    watcher.send(.connected(F.perdixFound.id))
    await link.untilHeld()
    watcher.send(.connected(F.oceanFound.id))
    link.holdBeforeEnd = false
    link.release()
    await engine.settled()
    #expect(link.downloads == 2)
    #expect(link.scans == 2)
    #expect(model.phase == .scanning)
  }

  @Test func aRetryGoesUnderTheSameKeyAndTheDiverIsToldOnce() async throws {
    let session = try await session()
    // Refused while the walk ran, and again at its end.
    server.answerAtOnce { index in
      index < 2 ? .json(#"{"detail":"Server error"}"#, status: 503) : nil
    }
    let engine = try await walked(session)
    #expect(engine.archives.count == 1)
    #expect(engine.archives.first?.refusal == nil)
    #expect(notifier.posted.isEmpty)
    let archive = try #require(engine.archives.first)
    #expect(engine.lastTries == [archive.id: "Last try: the server answered 503"])

    engine.upload()
    await engine.settled()
    engine.upload()
    await engine.settled()
    let keys = server.atOnce.map(\.key)
    #expect(keys.count == 3)
    #expect(Set(keys).count == 1)
    #expect(engine.archives.isEmpty)
    #expect(engine.lastTries.isEmpty)
    #expect(!engine.isUploading)
    #expect(notifier.posted.map(\.title) == ["1 new dive imported"])
    #expect(
      watchLines().filter { $0.hasPrefix("upload ") } == [
        "upload \(archive.id): answered 503", "upload \(archive.id): answered 503",
        "upload \(archive.id): imported",
      ])
  }

  @Test(arguments: [409, 429, 500])
  func aConflictABudgetOrAServerErrorIsTriedAgainLater(status: Int) async throws {
    let session = try await session()
    server.answerAtOnce { _ in .json(#"{"detail":"Try later"}"#, status: status) }
    let engine = try await walked(session)
    // Sent while the walk ran, and again at its end.
    #expect(server.atOnce.count == 2)
    #expect(engine.archives.count == 1)
    #expect(engine.archives.first?.refusal == nil)
    engine.upload()
    await engine.settled()
    #expect(server.atOnce.count == 3)
    #expect(
      engine.lastTries.values.map { $0 } == ["Last try: the server answered \(status)"])
  }

  @Test func anUnreadableAnswerIsSaidBeneathTheDownloadThatWaits() async throws {
    let session = try await session()
    server.answerAtOnce { _ in .json(#"{"unexpected":true}"#, status: 201) }
    let engine = try await walked(session)
    let archive = try #require(engine.archives.first)
    #expect(archive.refusal == nil)
    #expect(engine.lastTries[archive.id]?.hasPrefix("Last try: ") == true)
    #expect(watchLines().last == "upload \(archive.id): unreadable response")
  }

  @Test func aRefusalIsKeptWithItsSentenceAndNotSentAgainByItself() async throws {
    let session = try await session()
    server.answerAtOnce { _ in
      .json(#"{"detail":"This archive is not one OpenDiving reads."}"#, status: 422)
    }
    let engine = try await walked(session)
    #expect(
      engine.archives.first?.refusal
        == .server(message: "This archive is not one OpenDiving reads."))
    engine.upload()
    await engine.settled()
    #expect(server.atOnce.count == 1)
    #expect(notifier.posted.isEmpty)
  }

  @Test func anImportSinceDeletedTakesTheArchiveOffThePhoneAndSaysNothing() async throws {
    let session = try await session()
    server.answerAtOnce { _ in .json(#"{"detail":"Deleted"}"#, status: 410) }
    let engine = try await walked(session)
    #expect(engine.archives.isEmpty)
    #expect(downloads(session).archives().isEmpty)
    #expect(notifier.posted.isEmpty)
  }

  @Test func aServerThatCannotApplyAtOnceIsAskedToDiscardThePendingImport() async throws {
    let session = try await session()
    server.ignoreApply()
    let engine = try await walked(session)
    #expect(server.uploads.count == 1)
    #expect(server.discards == ["status=pending"])
    #expect(server.pendingUUID == nil)
    #expect(engine.archives.first?.refusal == .notAppliedAtOnce)
    #expect(notifier.posted.isEmpty)
  }

  @Test func signedOutTheDivesWaitForASignInAndTheDiverIsToldOnce() async throws {
    // An earlier load left the pointer the walk keeps for; this process has no session.
    _ = try await session()
    let session = Session(
      transport: server, secrets: InMemorySecretStore([:]),
      activeOrigin: InMemoryActiveOriginStore(ImportServer.origin),
      background: NoBackgroundExecution(), connectivity: route, applicationSupport: root,
      userAgent: ClientHarness.userAgent)
    let engine = try await walked(session, dives: F.perdixDownload)
    #expect(engine.archives.count == 1)
    #expect(server.atOnce.isEmpty)
    #expect(notifier.posted.map(\.title) == ["Sign in to import 2 dives"])
    #expect(
      notifier.posted.first?.body
        == "Downloaded from Shearwater Perdix 3. The dives stay on this phone until you sign in.")
    engine.upload()
    await engine.settled()
    #expect(notifier.posted.count == 1)
  }

  @Test func aProcessWhoseAccountHasNotLoadedLoadsItQuietlyFirst() async throws {
    let session = try await session(loaded: false)
    // An earlier load left the pointer the walk keeps for.
    try await session.loadAccount()
    let fresh = Session(
      transport: server,
      secrets: InMemorySecretStore([ImportServer.origin.description: "refresh"]),
      activeOrigin: InMemoryActiveOriginStore(ImportServer.origin),
      background: NoBackgroundExecution(), connectivity: route, applicationSupport: root,
      userAgent: ClientHarness.userAgent, accessToken: "live")
    try pair(fresh, F.perdix, at: F.perdixFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, F.perdixDownload)]
    var loads = 0
    let engine = engine(fresh) {
      loads += 1
      try? await fresh.loadAccount()
    }
    watcher.send(.connected(F.perdixFound.id))
    await engine.settled()
    #expect(loads >= 1)
    #expect(server.atOnce.count == 1)
    #expect(engine.archives.isEmpty)
  }

  @Test func nothingIsSaidOfAWalkThatFoundNothingNew() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, [])]
    let engine = engine(session)
    watcher.send(.connected(F.perdixFound.id))
    await engine.settled()
    #expect(server.atOnce.isEmpty)
    #expect(notifier.posted.isEmpty)
  }

  // MARK: - What the logbook holds

  /// `count` of the Perdix's dives as ``perdixDives(_:)`` makes them, each with the facts its
  /// index record gives: a wall clock a day apart, the length and the depth.
  private func listedPerdixDives(_ count: Int) -> [DownloadedDive] {
    perdixDives(count).enumerated().map { index, dive in
      DownloadedDive(
        identity: dive.identity, fingerprint: dive.fingerprint, bytes: dive.bytes,
        reading: dive.reading,
        facts: ListedDiveFacts(
          start: .wallClock(F.clock("2026-10-\(25 - index)T09:14:07")),
          length: TimeInterval(3000 + index), maxDepth: 30 + Double(index)))
    }
  }

  /// The listing a family that lists before it reads yields for `dives`, each new.
  private func listing(_ dives: [DownloadedDive]) -> DiveComputerListing {
    DiveComputerListing(
      dives: dives.count, newDives: dives.count,
      downloads: dives.map { .init(fingerprint: $0.fingerprint, facts: $0.facts ?? .init()) })
  }

  private func uuid(_ dive: DownloadedDive) -> UUID {
    DiveComputerArchive.diveUUID(dive.identity, fingerprint: dive.fingerprint)
  }

  @Test func aDiveTheLogbookHoldsIsLeftOutAndTheWalkTakesTheRestInOrder() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    let dives = listedPerdixDives(3)
    server.holdInLogbook([uuid(dives[1])])
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    await engine.settled()

    #expect(
      server.knownQueries
        == [
          KnownDivesQuery(
            serial: "D9772626",
            dives: [
              .init(uuid: uuid(dives[0]), startedAt: "2026-10-25T09:14:07"),
              .init(uuid: uuid(dives[1]), startedAt: "2026-10-24T09:14:07"),
              .init(uuid: uuid(dives[2]), startedAt: "2026-10-23T09:14:07"),
            ])
        ])
    #expect(link.leftOut == [[dives[1].fingerprint]])
    #expect(walk.listing?.newDives == 2)
    #expect(walk.divesDownloaded == 2)
    #expect(walk.outcome?.sentence == "2 dives downloaded.")
    #expect(try sentDives().flatMap { $0 } == ["perdix dive 0", "perdix dive 2"])
    // The fingerprint moves past what was left out as past what was taken.
    #expect(
      computers(session).record(family: .shearwaterPetrel, serial: "D9772626")?.fingerprint
        == dives[0].fingerprint)
  }

  @Test func aWalkWhoseEveryDiveTheLogbookHoldsTakesNoneAndSaysSo() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    let dives = listedPerdixDives(2)
    server.holdInLogbook(Set(dives.map(uuid)))
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    await engine.settled()

    #expect(walk.listing?.newDives == 0)
    #expect(walk.divesDownloaded == 0)
    // The walk read the whole computer, having no fingerprint to start from.
    #expect(walk.outcome?.kind == .inLogbook)
    #expect(walk.outcome?.sentence == DiveComputerText.allInLogbook)
    #expect(server.atOnce.isEmpty)
    #expect(downloads(session).walks().isEmpty)
    #expect(
      computers(session).record(family: .shearwaterPetrel, serial: "D9772626")?.fingerprint
        == dives[0].fingerprint)
  }

  /// A server without the route, one that refuses the question, and one that fails: the walk
  /// takes what it takes today.
  @Test(arguments: [nil, 403, 500] as [Int?])
  func withNoAnswerFromTheServerTheWalkTakesWhatItTakesToday(status: Int?) async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    let dives = listedPerdixDives(3)
    if let status {
      server.holdInLogbook(Set(dives.map(uuid)))
      server.answerKnownDives { _ in .json(#"{"detail":"No"}"#, status: status) }
    }
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    await engine.settled()
    #expect(server.knownQueries.count == 1)
    #expect(link.leftOut == [[]])
    #expect(walk.divesDownloaded == 3)
  }

  @Test func withNoRouteTheServerIsNotAskedAndTheWalkTakesEveryDive() async throws {
    let session = try await session()
    route.isRouteAvailable = false
    try pair(session, F.perdix, at: F.perdixFound.id)
    let dives = listedPerdixDives(3)
    server.holdInLogbook(Set(dives.map(uuid)))
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    await engine.settled()
    #expect(server.knownQueries.isEmpty)
    #expect(walk.divesDownloaded == 3)
  }

  /// A walk kept for the last account before this process loaded one may be another account's.
  @Test func beforeTheAccountLoadsTheServerIsNotAsked() async throws {
    let earlier = try await session()
    let fresh = Session(
      transport: server,
      secrets: InMemorySecretStore([ImportServer.origin.description: "refresh"]),
      activeOrigin: InMemoryActiveOriginStore(ImportServer.origin),
      background: NoBackgroundExecution(), connectivity: route, applicationSupport: root,
      userAgent: ClientHarness.userAgent, accessToken: "live")
    _ = earlier
    try pair(fresh, F.perdix, at: F.perdixFound.id)
    let dives = listedPerdixDives(2)
    server.holdInLogbook(Set(dives.map(uuid)))
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(fresh)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    await engine.settled()
    #expect(server.knownQueries.isEmpty)
    #expect(walk.divesDownloaded == 2)
  }

  @Test func aServerThatDoesNotAnswerWithinTenSecondsIsNotWaitedFor() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    let dives = listedPerdixDives(2)
    server.holdInLogbook(Set(dives.map(uuid)))
    server.answerKnownDives { _ in
      try await Task.sleep(for: .seconds(60 * 60))
      return nil
    }
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let clock = MovingClock(F.moment)
    let engine = engine(session, clock: clock)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    await until { server.knownQueries.count == 1 && clock.sleeping > 0 }
    clock.pass(9)
    for _ in 0..<100 { await Task.yield() }
    #expect(link.leftOut.isEmpty)
    #expect(walk.divesDownloaded == 0)
    clock.pass(1)
    await until { !link.leftOut.isEmpty }
    #expect(link.leftOut == [[]])
    await until { walk.divesDownloaded == 2 }
    #expect(walk.divesDownloaded == 2)
    await engine.settled()
  }

  /// No dive is read while the engine waits for the server: the link holds until it answers.
  @Test func noDiveIsReadBeforeTheServerHasAnswered() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    let dives = listedPerdixDives(2)
    server.holdInLogbook([uuid(dives[0])])
    let (gate, open) = AsyncStream<Void>.makeStream()
    server.answerKnownDives { _ in
      for await _ in gate { break }
      return nil
    }
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    await until { server.knownQueries.count == 1 }
    for _ in 0..<100 { await Task.yield() }
    #expect(walk.divesDownloaded == 0)
    #expect(walk.listing == nil)
    #expect(downloads(session).walks().isEmpty)
    open.yield()
    await engine.settled()
    #expect(link.leftOut == [[dives[0].fingerprint]])
    #expect(walk.divesDownloaded == 1)
  }

  /// A Nautic's start is an instant: in the offset its summary logged, else in UTC.
  @Test func anOceansDivesAreAskedForByTheirInstant() async throws {
    let session = try await session()
    try pair(session, F.ocean, at: F.oceanFound.id)
    let logged = Date(timeIntervalSince1970: 1_793_016_109)
    let unlogged = Date(timeIntervalSince1970: 1_792_836_000)
    let dives = zip(F.oceanDownload, [(logged, 10800), (unlogged, nil)] as [(Date, Int?)]).map {
      dive, start in
      DownloadedDive(
        identity: dive.identity, fingerprint: dive.fingerprint, bytes: dive.bytes,
        reading: dive.reading,
        facts: ListedDiveFacts(start: .instant(start.0, offsetSeconds: start.1)))
    }
    server.holdInLogbook([])
    link.scripts = [FakeDiveComputerLink.script(F.ocean, listing: listing(dives), dives)]
    let engine = engine(session)
    let walk = try #require(engine.start(F.oceanFound, choosing: false))
    // The dives logged no zone, and the watch reported none.
    await until { walk.phase == .askingTimeZone }
    engine.cancel(walk)
    await engine.settled()
    #expect(
      server.knownQueries.first?.dives
        == [
          .init(uuid: uuid(dives[0]), startedAt: "2026-10-26T15:01:49+03:00"),
          .init(uuid: uuid(dives[1]), startedAt: "2026-10-24T10:00:00+00:00"),
        ])
    #expect(server.knownQueries.first?.serial == "253810000400")
  }

  @Test func aListPastTheBoundIsAskedInParts() async throws {
    let session = try await session()
    try pair(session, F.perdix, at: F.perdixFound.id)
    let downloads = (0..<2001).map { index in
      DiveComputerListing.Download(
        fingerprint: Data([UInt8(index >> 8), UInt8(index & 0xFF), 0, 1]),
        facts: ListedDiveFacts(start: .wallClock(F.clock("2026-10-25T09:14:07"))))
    }
    let held = downloads[2000]
    server.holdInLogbook([DiveComputerArchive.diveUUID(F.perdix, fingerprint: held.fingerprint)])
    link.scripts = [
      FakeDiveComputerLink.script(
        F.perdix, listing: DiveComputerListing(dives: 2001, newDives: 2001, downloads: downloads),
        [])
    ]
    let engine = engine(session)
    engine.start(F.perdixFound, choosing: false)
    await engine.settled()
    #expect(server.knownQueries.map(\.dives.count) == [2000, 1])
    #expect(link.leftOut == [[held.fingerprint]])
  }

  /// From the list until the server answers, a dive's facts are where the dive is: with the
  /// walk's queue, the dive the walk keeps, and its archive.
  @Test func theFactsStayWithADiveUntilItsImportIsAnswered() async throws {
    let session = try await session()
    route.isRouteAvailable = false
    try pair(session, F.perdix, at: F.perdixFound.id)
    let dives = listedPerdixDives(3)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    link.holdBefore = 3
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    await link.untilHeld()
    await until { walk.divesDownloaded == 1 }
    #expect(walk.queue.map(\.fingerprint) == dives.dropFirst().map(\.fingerprint))
    #expect(walk.inTransfer?.facts == dives[1].facts)
    #expect(walk.diveUUID(try #require(walk.queue.first)) == uuid(dives[1]))
    #expect(
      engine.divesOnPhone.map(\.id) == [uuid(dives[0])]
        && engine.divesOnPhone.first?.facts == dives[0].facts
        && engine.divesOnPhone.first?.wait == .route)
    let kept = try #require(downloads(session).walks().first)
    #expect(kept.dives.map(\.facts) == [dives[0].facts])
    link.release()
    await engine.settled()

    #expect(walk.queue.isEmpty)
    let archive = try #require(downloads(session).archives().first)
    #expect(archive.facts == Dictionary(uniqueKeysWithValues: dives.map { (uuid($0), $0.facts!) }))
    #expect(engine.divesOnPhone.map(\.id) == dives.map(uuid))
    #expect(engine.divesOnPhone.map(\.archive) == Array(repeating: archive.id, count: 3))
    #expect(engine.divesOnPhone.map(\.wait) == Array(repeating: .route, count: 3))

    route.isRouteAvailable = true
    engine.upload()
    await engine.settled()
    #expect(engine.divesOnPhone.isEmpty)
  }

  @Test func whatTheDivesOnThePhoneWaitForFollowsTheirArchive() async throws {
    let session = try await session()
    let engine = try await walked(session, route: false, dives: listedPerdixDives(1))
    #expect(engine.divesOnPhone.map(\.wait) == [.route])
    let archive = try #require(engine.archives.first)
    var refused = archive
    refused.refusal = .server(message: nil)
    try downloads(session).save(refused)
    engine.reload()
    #expect(engine.divesOnPhone.map(\.wait) == [.refused])
    var record = try #require(
      computers(session).record(family: .shearwaterPetrel, serial: "D9772626"))
    record.awaitsOrder = true
    try computers(session).save(record)
    try downloads(session).save(archive)
    engine.reload()
    #expect(engine.divesOnPhone.map(\.wait) == [.order])
  }

  @Test func anArchiveTheServerDidNotTakeOnItsLastTryWaitsToBeTriedAgain() async throws {
    let session = try await session()
    server.answerAtOnce { _ in .json(#"{"detail":"Try later"}"#, status: 503) }
    let engine = try await walked(session, dives: listedPerdixDives(1))
    #expect(engine.divesOnPhone.map(\.wait) == [.retry])
  }

  /// A walk kept for the last account before this process loaded one keeps its dives until it
  /// ends, which asks nothing of the diver; with no route they wait for the route.
  @Test func aWalkBegunBeforeTheAccountLoadedKeepsItsDivesUntilItEnds() async throws {
    _ = try await session()
    let fresh = Session(
      transport: server,
      secrets: InMemorySecretStore([ImportServer.origin.description: "refresh"]),
      activeOrigin: InMemoryActiveOriginStore(ImportServer.origin),
      background: NoBackgroundExecution(), connectivity: route, applicationSupport: root,
      userAgent: ClientHarness.userAgent, accessToken: "live")
    try pair(fresh, F.perdix, at: F.perdixFound.id)
    let dives = listedPerdixDives(2)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    link.holdBefore = 3
    let engine = engine(fresh)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    await link.untilHeld()
    await until { walk.divesDownloaded == 1 }
    #expect(engine.divesOnPhone.map(\.wait) == [.walkEnd])
    route.isRouteAvailable = false
    engine.upload()
    #expect(engine.divesOnPhone.map(\.wait) == [.route])
    link.release()
    await engine.settled()
  }

  /// The rows above the logbook: the dive being read and those after it from the walk's queue,
  /// the dives the walk keeps from the phone, one each, until the import is answered.
  @Test func aDownloadsDivesStandAsRowsUntilTheyLand() async throws {
    let session = try await session()
    route.isRouteAvailable = false
    try pair(session, F.perdix, at: F.perdixFound.id)
    let dives = listedPerdixDives(3)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    link.holdBefore = 3
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    await link.untilHeld()
    await until { walk.divesDownloaded == 1 }
    let rows = engine.downloadRows(units: .metric)
    #expect(rows.map(\.id) == dives.map { uuid($0).uuidString })
    #expect(rows.map(\.line) == [.waitingForInternet, .syncing, .waiting])
    #expect(rows.allSatisfy { $0.opens == .diveComputers })
    link.release()
    await engine.settled()

    #expect(
      engine.downloadRows(units: .metric).map(\.line)
        == Array(repeating: .waitingForInternet, count: 3))
    #expect(engine.downloadRows(units: .metric).allSatisfy { $0.opens == .waitingToSync })
    route.isRouteAvailable = true
    engine.upload()
    await engine.settled()
    #expect(engine.downloadRows(units: .metric).isEmpty)
  }

  /// The Dives tab open before the download starts draws a row for each chosen dive as soon as
  /// the walk has listed it, the first reading *Syncing* before anything is read.
  @Test func aListedDiveStandsAsARowOnScreenBeforeAnyDiveIsRead() async throws {
    let session = try await session()
    let dives = listedPerdixDives(3)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    link.holdBefore = 2
    let engine = engine(session)
    let screen = RowsOnScreen(engine)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    let choice = try await asked(walk)
    engine.choose(Set(choice.dives.map(\.fingerprint)), for: walk)
    await link.untilHeld()
    await until { screen.rows.count == 3 }

    #expect(walk.divesDownloaded == 0)
    #expect(screen.rows.map(\.id) == dives.map { uuid($0).uuidString })
    #expect(screen.rows.map(\.line) == [.syncing, .waiting, .waiting])
    link.release()
    await engine.settled()
    #expect(screen.rows.isEmpty)
  }

  // MARK: - Which dives to download

  private func perdixRecord(_ session: Session) -> DiveComputerRecord? {
    computers(session).record(family: .shearwaterPetrel, serial: "D9772626")
  }

  /// Waits for the walk's question or list.
  private func asked(_ walk: DiveComputerWalk) async throws -> DownloadChoice {
    await until { walk.choice != nil || walk.phase == .finished }
    return try #require(walk.choice)
  }

  @Test func aWatchedWalkOfANewComputerAsksWithTheCountOfDivesTheLogbookLacks() async throws {
    let session = try await session()
    let dives = listedPerdixDives(3)
    server.holdInLogbook([uuid(dives[1])])
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    let choice = try await asked(walk)

    #expect(walk.phase == .choosingDives)
    #expect(choice.stage == .question)
    #expect(choice.checked)
    #expect(choice.dives.map(\.fingerprint) == [dives[0], dives[2]].map(\.fingerprint))
    // Nothing is read while the diver decides.
    #expect(walk.divesDownloaded == 0)
    #expect(perdixRecord(session)?.awaitsQuestion == true)

    engine.choose(Set(choice.dives.map(\.fingerprint)), for: walk)
    await engine.settled()
    #expect(try sentDives().flatMap { $0 } == ["perdix dive 0", "perdix dive 2"])
    #expect(perdixRecord(session)?.answeredQuestion == true)
    #expect(perdixRecord(session)?.fingerprint == dives[0].fingerprint)
  }

  @Test func aComputerPairedUnderAnotherAccountAsksAndUnwatchedTakesNothing() async throws {
    let session = try await session()
    // Paired, with a fingerprint, while account B was signed in: A has no progress for it.
    try DiveComputerStore(
      store: session.store, origin: ImportServer.origin, account: ImportServer.accountB
    ).save(
      DiveComputerRecord(
        identity: F.perdix, peripheral: F.perdixFound.id, fingerprint: F.fingerprint(9)))
    let record = DiveComputerRecord(identity: F.perdix).id
    let dives = listedPerdixDives(2)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(session)
    _ = watcher.take()

    watcher.send(.connected(F.perdixFound.id))
    await engine.settled()
    #expect(link.downloads == 0)
    #expect(perdixRecord(session)?.fingerprint == nil)
    #expect(
      DiveComputerStatus.line(
        try #require(perdixRecord(session)), walk: nil, archives: [], held: [])
        == DiveComputerText.awaitsQuestion)
    #expect(engine.awaitingQuestion == [record])
    #expect(notifier.posted == [.question(from: "Shearwater Perdix 3", record: record)])

    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    let choice = try await asked(walk)
    #expect(choice.dives.count == 2)
    engine.cancel(walk)
    await engine.settled()
  }

  /// Saves the Perdix as a computer paired on the phone that the account has no progress for.
  private func pairAwaitingPerdix(_ session: Session) throws -> DiveComputerRecord {
    let record = DiveComputerRecord(identity: F.perdix, peripheral: F.perdixFound.id)
    try computers(session).save(record)
    return record
  }

  @Test func aComputerAwaitingItsQuestionSaysSoAtItsFirstConnectionAndAtNoLaterOne() async throws {
    let session = try await session()
    let record = try pairAwaitingPerdix(session)
    let first = engine(session)

    watcher.send(.connected(F.perdixFound.id))
    await first.settled()
    #expect(link.downloads == 0)
    let notice = try #require(notifier.posted.first)
    #expect(notice == .question(from: "Shearwater Perdix 3", record: record.id))
    #expect(notice.target == .diveQuestion(record.id))
    #expect(perdixRecord(session)?.awaitsQuestion == true)

    watcher.send(.disconnected(F.perdixFound.id, reason: nil))
    watcher.send(.connected(F.perdixFound.id))
    await first.settled()
    #expect(notifier.posted.count == 1)

    // Nor in a later process, which reads what was said from the account's progress.
    let later = engine(session, now: F.moment.addingTimeInterval(3600))
    watcher.send(.connected(F.perdixFound.id))
    await later.settled()
    #expect(notifier.posted.count == 1)
    #expect(link.downloads == 0)
  }

  /// Said before the account loaded, it is kept as everything written then is: for the account
  /// the load names.
  @Test func whatWasSaidBeforeTheAccountLoadedIsMarkedAsWrittenThen() async throws {
    let first = try await session()
    _ = try pairAwaitingPerdix(first)
    let later = try await session(loaded: false)
    let engine = engine(later)

    watcher.send(.connected(F.perdixFound.id))
    await engine.settled()
    #expect(notifier.posted.count == 1)
    let saved = try #require(perdixRecord(later))
    #expect(saved.questionAnnounced)
    #expect(saved.receivedBeforeAccountKnown)
  }

  /// The list, or the computer's own page, in front of the diver: the connection starts their
  /// download of it, which asks, and nothing is posted.
  @Test(arguments: [false, true])
  func underTheScreenAConnectionOfAComputerAwaitingItsQuestionAsksIt(_ onItsPage: Bool)
    async throws
  {
    let session = try await session()
    let record = try pairAwaitingPerdix(session)
    let dives = listedPerdixDives(2)
    server.holdInLogbook([])
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(session)
    let downloads = DiveComputerDownloads(engine: engine, zone: F.helsinki)
    downloads.screenAppeared()
    await downloads.model.watch()
    if onItsPage {
      downloads.screenAppeared(page: record.id)
      downloads.screenDisappeared()
    }
    _ = watcher.take()

    watcher.send(.connected(F.perdixFound.id))
    let walk = try #require(engine.walk)
    #expect(walk.watched)
    #expect(try await asked(walk).stage == .question)
    #expect(downloads.model.phase == .choosingDives)
    #expect(notifier.posted.isEmpty)
    #expect(perdixRecord(session)?.questionAnnounced == false)
    // The connection is the walk's: the watch's request is withdrawn, not closed to be asked again.
    #expect(watcher.take().allSatisfy { $0 == .disarm(F.perdixFound.id) })
    #expect(!watchLines().contains { $0.hasPrefix("closing") })

    engine.cancel(walk)
    await engine.settled()
  }

  /// Where the question would open unseen — the screen left, or another computer's page over the
  /// list — the connection says so instead.
  @Test(arguments: [false, true])
  func awayFromTheListAConnectionSaysTheQuestionStands(_ underAnotherPage: Bool) async throws {
    let session = try await session()
    _ = try pairAwaitingPerdix(session)
    let engine = engine(session)
    let downloads = DiveComputerDownloads(engine: engine, zone: F.helsinki)
    downloads.screenAppeared()
    await downloads.model.watch()
    if underAnotherPage {
      downloads.screenAppeared(page: DiveComputerRecord(identity: F.ocean).id)
    }
    downloads.screenDisappeared()

    watcher.send(.connected(F.perdixFound.id))
    await engine.settled()
    #expect(engine.walk == nil)
    #expect(link.downloads == 0)
    #expect(notifier.posted.count == 1)
  }

  /// Answered, the question no longer stands, and the download it started runs on under the
  /// screen: the row, the page and the button stop saying the choice is awaited at the answer.
  @Test func theAnswerStopsTheRowThePageAndTheButtonSayingTheQuestionStands() async throws {
    let session = try await session()
    let record = try pairAwaitingPerdix(session)
    let dives = listedPerdixDives(2)
    server.holdInLogbook([])
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    link.holdBeforeEnd = true
    let engine = engine(session)
    let downloads = DiveComputerDownloads(engine: engine, zone: F.helsinki)
    let model = downloads.model
    await model.watch()
    #expect(model.download(record, choosing: false))
    _ = try await asked(try #require(engine.walk))
    #expect(model.record(record.id)?.automaticAwaitsQuestion == true)
    #expect(downloads.asksWhichDives)

    model.downloadAllListed()
    await link.untilHeld()
    let answered = try #require(model.record(record.id))
    #expect(DiveComputerPageContent(answered).awaitsQuestion == nil)
    #expect(
      DiveComputerStatus.line(answered, walk: nil, archives: [], held: [])
        != DiveComputerText.awaitsQuestion)
    #expect(!downloads.asksWhichDives)

    link.release()
    await engine.settled()
  }

  /// Left open on the list with the app behind, nobody is looking: the question would wait
  /// unseen with the computer held open.
  @Test func behindTheAppAConnectionSaysTheQuestionStandsWhateverScreenWasLeftOpen() async throws {
    let session = try await session()
    let record = try pairAwaitingPerdix(session)
    let engine = engine(session)
    let downloads = DiveComputerDownloads(engine: engine, zone: F.helsinki)
    downloads.screenAppeared()
    await downloads.model.watch()
    engine.foregroundChanged(false)

    watcher.send(.connected(F.perdixFound.id))
    await engine.settled()
    #expect(engine.walk == nil)
    #expect(link.downloads == 0)
    #expect(notifier.posted == [.question(from: "Shearwater Perdix 3", record: record.id)])
  }

  /// A hand-over's request can complete for a computer whose switch is off: no automatic
  /// download waits for the answer, so nothing is said.
  @Test func aConnectionOfAComputerWhoseSwitchIsOffAsksNothing() async throws {
    let session = try await session()
    var record = DiveComputerRecord(identity: F.perdix, peripheral: F.perdixFound.id)
    record.downloadsAutomatically = false
    try computers(session).save(record)
    let engine = engine(session)
    let downloads = DiveComputerDownloads(engine: engine, zone: F.helsinki)
    downloads.screenAppeared()
    await downloads.model.watch()

    #expect(!engine.connected(F.perdixFound.id, record: record, handedOver: true))
    await engine.settled()
    #expect(engine.walk == nil)
    #expect(link.downloads == 0)
    #expect(notifier.posted.isEmpty)
    #expect(perdixRecord(session)?.questionAnnounced == false)
  }

  /// The outcome of a download the diver started stays on the screen: a computer connecting
  /// does not take it away to ask.
  @Test func overTheDiversOwnOutcomeAConnectionSaysTheQuestionStands() async throws {
    let session = try await session()
    _ = try pairAwaitingPerdix(session)
    try pair(session, F.ocean, at: F.oceanFound.id)
    link.scripts = [FakeDiveComputerLink.script(F.ocean, [])]
    let engine = engine(session)
    let downloads = DiveComputerDownloads(engine: engine, zone: F.helsinki)
    downloads.screenAppeared()
    let model = downloads.model
    await model.watch()
    let ocean = try #require(model.record(DiveComputerRecord(identity: F.ocean).id))
    #expect(model.download(ocean, choosing: false))
    await model.settled()
    let outcome = try #require(model.outcome)

    watcher.send(.connected(F.perdixFound.id))
    await engine.settled()
    #expect(model.outcome == outcome)
    #expect(link.downloads == 1)
    #expect(
      notifier.posted.map(\.target)
        == [.diveQuestion(DiveComputerRecord(identity: F.perdix).id)])
  }

  /// *Download all N dives* takes every dive the logbook lacks; the list takes those chosen, and
  /// what was not chosen is kept as dives the phone need not take; *Only future dives* takes none
  /// and moves the fingerprint past them all.
  @Test(arguments: ["all", "some", "none"])
  func eachChoiceTakesWhatItSaysAndKeepsTheRestAsNotToTake(_ answer: String) async throws {
    let session = try await session()
    let dives = listedPerdixDives(3)
    server.holdInLogbook([uuid(dives[2])])
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    let choice = try await asked(walk)
    let chosen: [DownloadedDive]
    switch answer {
    case "all": chosen = [dives[0], dives[1]]
    case "some":
      engine.showList(for: walk)
      #expect(walk.choice?.stage == .list)
      chosen = [dives[1]]
    default: chosen = []
    }
    #expect(choice.dives.count == 2)
    engine.choose(Set(chosen.map(\.fingerprint)), for: walk)
    await engine.settled()

    #expect(walk.divesDownloaded == chosen.count)
    #expect(try sentDives().flatMap { $0 }.count == chosen.count)
    #expect(perdixRecord(session)?.answeredQuestion == true)
    if answer == "none" {
      #expect(walk.outcome?.sentence == DiveComputerText.onlyFutureChosen)
      #expect(perdixRecord(session)?.fingerprint == dives[0].fingerprint)
    }
    // The walk completed: the fingerprint moved, and what was kept as not to take went with it.
    let declined = dives.filter { !chosen.contains($0) }.map(uuid)
    #expect(downloads(session).allDelivered().isDisjoint(with: declined))
  }

  @Test func withNoDiveLeftNothingIsAskedAndTheOutcomeSaysTheyAreInTheLogbook() async throws {
    let session = try await session()
    let dives = listedPerdixDives(2)
    server.holdInLogbook(Set(dives.map(uuid)))
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    await engine.settled()
    #expect(walk.choice == nil)
    #expect(walk.outcome?.kind == .inLogbook)
    #expect(walk.outcome?.sentence == DiveComputerText.allInLogbook)
    #expect(perdixRecord(session)?.answeredQuestion == true)
  }

  /// A computer new to the account that lists nothing to take is answered, so a connection no
  /// longer passes it by.
  @Test func aWatchedWalkThatListsNothingCountsAsAnswered() async throws {
    let session = try await session()
    link.scripts = [
      FakeDiveComputerLink.script(F.perdix, listing: .init(dives: 0, newDives: 0), [])
    ]
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    await engine.settled()
    #expect(walk.choice == nil)
    let record = try #require(perdixRecord(session))
    #expect(record.answeredQuestion)
    #expect(!engine.awaitsQuestion(record, in: try #require(engine.keeping())))
  }

  @Test func aWalkBrokenAfterAChoiceResumesWithWhatWasChosenAndAsksNothing() async throws {
    let session = try await session()
    let dives = listedPerdixDives(3)
    let newer = DownloadedDive(
      identity: F.perdix, fingerprint: F.fingerprint(0x50), bytes: Data("perdix dive new".utf8),
      reading: .dive(F.perdixDive))
    server.holdInLogbook([])
    link.scripts = [
      // Broken after the first chosen dive.
      [.identified(F.perdix), .listing(listing(dives)), .dive(dives[0])]
        + [.finished(.init(.failed(status: "DC_STATUS_IO")))],
      // What a link that leaves out what the phone need not take lists next.
      FakeDiveComputerLink.script(
        F.perdix, listing: listing([newer, dives[2]]), [newer, dives[2]]),
    ]
    let engine = engine(session)
    let first = try #require(engine.start(F.perdixFound, choosing: false))
    _ = try await asked(first)
    engine.showList(for: first)
    engine.choose([dives[0].fingerprint, dives[2].fingerprint], for: first)
    await engine.settled()
    #expect(first.divesDownloaded == 1)
    #expect(perdixRecord(session)?.fingerprint == nil)

    let next = try #require(engine.start(F.perdixFound, choosing: false))
    await engine.settled()
    #expect(next.choice == nil)
    let notAgain = try #require(link.waitingTests.last)
    #expect(notAgain(F.perdix, dives[1].fingerprint))
    #expect(!notAgain(F.perdix, dives[2].fingerprint))
    #expect(!notAgain(F.perdix, newer.fingerprint))
    #expect(next.divesDownloaded == 2)
    #expect(perdixRecord(session)?.fingerprint == newer.fingerprint)
  }

  /// *Choose dives to download* sets the fingerprint aside, and keeps it aside until a walk
  /// completes, the dives it did not choose left out meanwhile.
  @Test func choosingSetsTheFingerprintAsideUntilAWalkCompletes() async throws {
    let session = try await session()
    var record = DiveComputerRecord(
      identity: F.perdix, peripheral: F.perdixFound.id, fingerprint: F.fingerprint(9))
    record.answeredQuestion = true
    try computers(session).save(record)
    let dives = listedPerdixDives(3)
    server.holdInLogbook([])
    link.scripts = [
      [.identified(F.perdix), .listing(listing(dives)), .dive(dives[1])]
        + [.finished(.init(.failed(status: "DC_STATUS_IO")))],
      FakeDiveComputerLink.script(F.perdix, listing: listing([dives[2]]), [dives[2]]),
    ]
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: true))
    let choice = try await asked(walk)
    #expect(choice.stage == .list)
    engine.choose([dives[1].fingerprint, dives[2].fingerprint], for: walk)
    await engine.settled()
    #expect(link.fingerprintsSet == [nil])
    #expect(perdixRecord(session)?.fingerprintSetAside == true)
    #expect(perdixRecord(session)?.fingerprint == F.fingerprint(9))

    let next = try #require(engine.start(F.perdixFound, choosing: false))
    await engine.settled()
    #expect(next.choice == nil)
    #expect(link.fingerprintsSet == [nil, nil])
    let notAgain = try #require(link.waitingTests.last)
    #expect(notAgain(F.perdix, dives[0].fingerprint))
    #expect(!notAgain(F.perdix, dives[2].fingerprint))
    #expect(perdixRecord(session)?.fingerprintSetAside == false)
    #expect(perdixRecord(session)?.fingerprint == dives[2].fingerprint)
  }

  /// A walk with the fingerprint set aside reads the whole computer, so where the logbook holds
  /// every dive it lists, it says so: from *Choose dives to download*, and from a walk resuming a
  /// choice. *No dives on this computer* is said only of a computer that lists none.
  @Test(arguments: [true, false])
  func aWalkWithTheFingerprintSetAsideSaysTheLogbookHoldsEveryDive(_ choosing: Bool) async throws {
    let session = try await session()
    var record = DiveComputerRecord(
      identity: F.perdix, peripheral: F.perdixFound.id, fingerprint: F.fingerprint(9))
    record.answeredQuestion = true
    record.fingerprintSetAside = !choosing
    try computers(session).save(record)
    let dives = listedPerdixDives(2)
    server.holdInLogbook(Set(dives.map(uuid)))
    link.scripts = [
      FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives),
      FakeDiveComputerLink.script(F.perdix, listing: .init(dives: 0, newDives: 0), []),
    ]
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: choosing))
    await engine.settled()
    #expect(link.fingerprintsSet == [nil])
    #expect(walk.choice == nil)
    #expect(walk.outcome?.kind == .inLogbook)
    #expect(walk.outcome?.sentence == DiveComputerText.allInLogbook)
    #expect(server.atOnce.isEmpty)

    let empty = try #require(engine.start(F.perdixFound, choosing: true))
    await engine.settled()
    #expect(empty.outcome?.sentence == DiveComputerText.noDives)
  }

  /// A walk resuming a choice passes over the dives the diver did not choose: the logbook holding
  /// the rest is not every dive on the computer.
  @Test func aResumedChoiceWithDivesNotChosenDoesNotSayTheLogbookHoldsEveryDive() async throws {
    let session = try await session()
    var record = DiveComputerRecord(
      identity: F.perdix, peripheral: F.perdixFound.id, fingerprint: F.fingerprint(9))
    record.answeredQuestion = true
    record.fingerprintSetAside = true
    try computers(session).save(record)
    let dives = listedPerdixDives(2)
    try downloads(session).choose([], declined: [uuid(dives[0])], of: record.id)
    server.holdInLogbook([uuid(dives[1])])
    // As the link walks it: the dive not chosen passed over before the rest is listed.
    link.scripts = [
      [
        .identified(F.perdix), .listing(listing([dives[1]])),
        .skipped(fingerprint: dives[0].fingerprint),
        .dive(dives[1]), .finished(.init(.complete)),
      ]
    ]
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    await engine.settled()
    #expect(walk.divesDownloaded == 0)
    #expect(walk.outcome?.kind != .inLogbook)
    #expect(walk.outcome?.kind == .nothingNew)
  }

  /// What the diver did not choose is the diver's, so a walk before the account loads leaves it
  /// out too, where it takes again what the server answered for.
  @Test func aWalkBeforeTheLoadStillLeavesOutWhatTheDiverDidNotChoose() async throws {
    let first = try await session()
    var record = DiveComputerRecord(identity: F.perdix, peripheral: F.perdixFound.id)
    record.answeredQuestion = true
    try computers(first).save(record)
    let dives = listedPerdixDives(3)
    try downloads(first).deliver([uuid(dives[2])], of: record.id)
    try downloads(first).choose([], declined: [uuid(dives[0])], of: record.id)
    let later = try await session(loaded: false)
    link.scripts = [FakeDiveComputerLink.script(F.perdix, [])]
    let engine = engine(later)
    _ = try #require(engine.start(F.perdixFound, choosing: false))
    await engine.settled()
    let notAgain = try #require(link.waitingTests.last)
    #expect(notAgain(F.perdix, dives[0].fingerprint))
    #expect(!notAgain(F.perdix, dives[1].fingerprint))
    #expect(!notAgain(F.perdix, dives[2].fingerprint))
  }

  @Test func forgettingAComputerTakesWhatTheDiverDidNotChooseWithIt() async throws {
    let session = try await session()
    let record = DiveComputerRecord(identity: F.perdix, peripheral: F.perdixFound.id)
    try computers(session).save(record)
    let dives = listedPerdixDives(2)
    try downloads(session).choose([uuid(dives[1])], declined: [uuid(dives[0])], of: record.id)
    #expect(downloads(session).allDeclined() == [uuid(dives[0])])
    computers(session).forget(record)
    #expect(downloads(session).allDeclined().isEmpty)
  }

  /// A computer forgotten and paired again on an account whose logbook holds every dive it
  /// lists takes none, asks nothing, and says so. The dives the server answered for after the
  /// fingerprint last moved, as the uploads that finish after a walk leave them, go with the
  /// computer: kept, the pairing's walk would pass every dive over before asking the server.
  @Test func aComputerPairedAgainWhereTheLogbookHoldsEveryDiveSaysSo() async throws {
    let session = try await session()
    let dives = listedPerdixDives(3)
    let record = DiveComputerRecord(
      identity: F.perdix, peripheral: F.perdixFound.id, fingerprint: dives[0].fingerprint)
    try computers(session).save(record)
    try downloads(session).deliver(dives.map(uuid), of: record.id)
    computers(session).forget(record)
    #expect(computers(session).records().isEmpty)
    #expect(downloads(session).allDelivered().isEmpty)

    server.holdInLogbook(Set(dives.map(uuid)))
    link.found = [F.perdixFound]
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    await engine.settled()

    #expect(link.asked == [listing(dives).downloads])
    #expect(walk.choice == nil)
    #expect(walk.divesDownloaded == 0)
    #expect(walk.outcome?.kind == .inLogbook)
    #expect(walk.outcome?.sentence == DiveComputerText.allInLogbook)
    #expect(server.atOnce.isEmpty)
    let paired = try #require(perdixRecord(session))
    #expect(paired.answeredQuestion)
    #expect(paired.fingerprint == dives[0].fingerprint)
  }

  /// A computer of a family that lists nothing never awaits the question: its first connection
  /// downloads every dive, as it always did.
  @Test func aComputerWhoseFamilyListsNothingDownloadsAtItsFirstConnection() async throws {
    let session = try await session()
    try computers(session).save(DiveComputerRecord(identity: F.mares, peripheral: F.maresFound.id))
    link.scripts = [FakeDiveComputerLink.script(F.mares, F.maresDownload)]
    let engine = engine(session)
    watcher.send(.connected(F.maresFound.id))
    await engine.settled()
    #expect(link.downloads == 1)
    #expect(!server.atOnce.isEmpty)
    let record = try #require(computers(session).record(family: F.mares.family, serial: "12345"))
    #expect(record.fingerprint == F.fingerprint(3))
    #expect(!record.answeredQuestion)
  }

  @Test func withNoAnswerTheListHoldsWhatThePhoneKnowsAndSaysSo() async throws {
    let session = try await session()
    route.isRouteAvailable = false
    let dives = listedPerdixDives(2)
    server.holdInLogbook(Set(dives.map(uuid)))
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    let choice = try await asked(walk)
    #expect(!choice.checked)
    #expect(choice.dives.count == 2)
    engine.cancel(walk)
    await engine.settled()
  }

  @Test func cancelAtTheQuestionTakesNothingAndLeavesItUnanswered() async throws {
    let session = try await session()
    let dives = listedPerdixDives(2)
    server.holdInLogbook([])
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    _ = try await asked(walk)
    engine.cancel(walk)
    await engine.settled()
    #expect(walk.divesDownloaded == 0)
    #expect(walk.outcome?.kind == .cancelled)
    #expect(server.atOnce.isEmpty)
    #expect(perdixRecord(session)?.awaitsQuestion == true)
  }

  // MARK: - Dives the logbook holds without the computer's original

  /// Pairs the Perdix with `fingerprint` set, its question answered.
  private func pairPerdix(_ session: Session, fingerprint: Data?) throws {
    var record = DiveComputerRecord(
      identity: F.perdix, peripheral: F.perdixFound.id, fingerprint: fingerprint)
    record.answeredQuestion = true
    try computers(session).save(record)
  }

  /// The question counts a held dive beside those the logbook lacks, and *Download all N dives*
  /// takes it after them; a dive held with its original is neither counted nor taken.
  @Test func theQuestionCountsAHeldDiveAndDownloadAllTakesItAfterTheRest() async throws {
    let session = try await session()
    // 0 lacked, 1 held without its original, 2 held with it, 3 lacked.
    let dives = listedPerdixDives(4)
    let holding = UUID()
    server.holdInLogbook([uuid(dives[2])], withoutOriginal: [uuid(dives[1]): holding])
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    let choice = try await asked(walk)

    #expect(server.knownQueries.flatMap(\.dives).map(\.uuid) == dives.map(uuid))
    #expect(choice.stage == .question)
    #expect(choice.notInLogbook.map(\.fingerprint) == [dives[0], dives[3]].map(\.fingerprint))
    #expect(choice.toUpdate.map(\.fingerprint) == [dives[1].fingerprint])
    #expect(choice.dives.count == 3)
    engine.choose(Set(choice.dives.map(\.fingerprint)), for: walk)
    await engine.settled()

    #expect(link.catchUps == [[dives[1].fingerprint]])
    #expect(walk.listing?.newDives == 3)
    #expect(walk.listing?.catchUp == 1)
    #expect(try sentDives().flatMap { $0 } == ["perdix dive 0", "perdix dive 3", "perdix dive 1"])
    #expect(perdixRecord(session)?.fingerprint == dives[0].fingerprint)
    #expect(downloads(session).allSentForOriginal() == [uuid(dives[1])])
  }

  /// Where the logbook holds every listed dive but some lack the computer's original, the
  /// question is asked of those alone.
  @Test func aComputerWhoseLogbookHoldsEveryDiveAsksWhereSomeCanBeUpdated() async throws {
    let session = try await session()
    let dives = listedPerdixDives(2)
    server.holdInLogbook([uuid(dives[0])], withoutOriginal: [uuid(dives[1]): UUID()])
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    let choice = try await asked(walk)
    #expect(choice.stage == .question)
    #expect(choice.notInLogbook.isEmpty)
    #expect(choice.toUpdate.map(\.fingerprint) == [dives[1].fingerprint])
    engine.choose([dives[1].fingerprint], for: walk)
    await engine.settled()
    #expect(try sentDives().flatMap { $0 } == ["perdix dive 1"])
    #expect(walk.outcome?.kind == .kept)
    #expect(perdixRecord(session)?.fingerprint == dives[0].fingerprint)
  }

  /// *Only future dives* takes no held dive, and the next walk, from the fingerprint it moved,
  /// neither asks about it nor takes it.
  @Test func onlyFutureDivesTakesNoHeldDiveInThatWalkOrTheNext() async throws {
    let session = try await session()
    let dives = listedPerdixDives(2)
    server.holdInLogbook([], withoutOriginal: [uuid(dives[1]): UUID()])
    link.scripts = [
      FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives),
      FakeDiveComputerLink.script(F.perdix, listing: .init(dives: 2, newDives: 0), []),
    ]
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    let choice = try await asked(walk)
    #expect(choice.toUpdate.count == 1)
    engine.choose([], for: walk)
    await engine.settled()
    #expect(walk.outcome?.sentence == DiveComputerText.onlyFutureChosen)
    #expect(server.atOnce.isEmpty)
    #expect(perdixRecord(session)?.fingerprint == dives[0].fingerprint)

    let next = try #require(engine.start(F.perdixFound, choosing: false))
    await engine.settled()
    #expect(next.choice == nil)
    #expect(link.fingerprintsSet.last == dives[0].fingerprint)
    #expect(server.knownQueries.count == 1)
    #expect(server.atOnce.isEmpty)
  }

  /// *Choose dives to download* lists the held dives under a section of their own; a held dive
  /// chosen is taken, and one not chosen is taken by neither that walk nor the next.
  @Test func theListOffersHeldDivesAndTakesOnlyThoseChosen() async throws {
    let session = try await session()
    try pairPerdix(session, fingerprint: F.fingerprint(9))
    // 0 lacked, 1 and 2 held without their original.
    let dives = listedPerdixDives(3)
    server.holdInLogbook([], withoutOriginal: [uuid(dives[1]): UUID(), uuid(dives[2]): UUID()])
    link.scripts = [
      // Broken after the chosen dive, so the next walk starts from the same place.
      Array(FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives).dropLast())
        + [.finished(.init(.failed(status: "DC_STATUS_IO")))],
      FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives),
    ]
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: true))
    let choice = try await asked(walk)
    #expect(choice.stage == .list)
    let sections = choice.sections(chosen: [], units: .metric)
    #expect(sections.map(\.id) == [.notInLogbook, .toUpdate])
    #expect(
      sections.map { $0.rows.map(\.fingerprint) }
        == [[dives[0]], [dives[1], dives[2]]].map {
          $0.map(\.fingerprint)
        })
    engine.choose([dives[1].fingerprint], for: walk)
    await engine.settled()
    #expect(try sentDives().flatMap { $0 } == ["perdix dive 1"])

    let next = try #require(engine.start(F.perdixFound, choosing: false))
    await engine.settled()
    #expect(next.choice == nil)
    let notAgain = try #require(link.waitingTests.last)
    #expect(notAgain(F.perdix, dives[0].fingerprint))
    #expect(notAgain(F.perdix, dives[2].fingerprint))
    #expect(try sentDives().flatMap { $0 } == ["perdix dive 1"])
  }

  /// A walk that asks nothing — the diver's *Download new dives* or one a connection starts —
  /// takes a held dive newer than the fingerprint, after the rest, and asks the server nothing of
  /// a dive behind it; the fingerprint ends where it would have with the dive left out.
  @Test(arguments: [true, false])
  func aWalkThatAsksNothingTakesAHeldDiveNewerThanTheFingerprint(_ watched: Bool) async throws {
    let session = try await session()
    // 0 held without its original, 1 lacked; the fingerprint is dive 2's, behind them.
    let dives = listedPerdixDives(3)
    try pairPerdix(session, fingerprint: dives[2].fingerprint)
    server.holdInLogbook([], withoutOriginal: [uuid(dives[0]): UUID(), uuid(dives[2]): UUID()])
    let new = Array(dives[..<2])
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(new), new)]
    let engine = engine(session)
    if watched {
      engine.start(F.perdixFound, choosing: false)
    } else {
      watcher.send(.connected(F.perdixFound.id))
    }
    await engine.settled()

    #expect(server.knownQueries.flatMap(\.dives).map(\.uuid) == new.map(uuid))
    #expect(try sentDives().flatMap { $0 } == ["perdix dive 1", "perdix dive 0"])
    let record = try #require(perdixRecord(session))
    #expect(record.fingerprint == dives[0].fingerprint)
    #expect(record.lastDownloaded == F.moment)
  }

  /// A walk broken off while it takes held dives is not complete: the fingerprint stays.
  @Test func aWalkBrokenOffDuringTheHeldDivesLeavesTheFingerprint() async throws {
    let session = try await session()
    let dives = listedPerdixDives(3)
    try pairPerdix(session, fingerprint: dives[2].fingerprint)
    server.holdInLogbook([], withoutOriginal: [uuid(dives[1]): UUID()])
    let new = Array(dives[..<2])
    link.scripts = [
      FakeDiveComputerLink.script(F.perdix, listing: listing(new), new, end: .init(.cancelled))
    ]
    let engine = engine(session)
    engine.start(F.perdixFound, choosing: false)
    await engine.settled()
    #expect(perdixRecord(session)?.fingerprint == dives[2].fingerprint)
  }

  /// A server that does not say whether a held dive has the computer's original is read as saying
  /// it has, and with no answer nothing is known to be held: the walk takes what it took before
  /// the server said.
  @Test(arguments: [false, true])
  func anAnswerThatDoesNotSayOrNoAnswerTakesNoHeldDive(_ answered: Bool) async throws {
    let session = try await session()
    let dives = listedPerdixDives(2)
    try pairPerdix(session, fingerprint: F.fingerprint(9))
    if answered {
      server.holdInLogbook([uuid(dives[1])])
    } else {
      server.holdInLogbook([], withoutOriginal: [uuid(dives[1]): UUID()])
      server.answerKnownDives { _ in .json(#"{"detail":"No"}"#, status: 500) }
    }
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(session)
    engine.start(F.perdixFound, choosing: false)
    await engine.settled()
    #expect(link.catchUps == [[]])
    #expect(
      try sentDives().flatMap { $0 }
        == (answered ? ["perdix dive 0"] : ["perdix dive 0", "perdix dive 1"]))
  }

  /// Once answered, a dive taken for its original is neither counted nor listed again, though
  /// the server still says it lacks it.
  @Test func aDiveSentForItsOriginalIsNotOfferedAgain() async throws {
    let session = try await session()
    let dives = listedPerdixDives(2)
    try pairPerdix(session, fingerprint: F.fingerprint(9))
    server.holdInLogbook([], withoutOriginal: [uuid(dives[1]): UUID()])
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(session)
    engine.start(F.perdixFound, choosing: false)
    await engine.settled()
    #expect(try sentDives().flatMap { $0 } == ["perdix dive 0", "perdix dive 1"])
    #expect(downloads(session).allSentForOriginal() == [uuid(dives[1])])

    server.holdInLogbook([uuid(dives[0])], withoutOriginal: [uuid(dives[1]): UUID()])
    let walk = try #require(engine.start(F.perdixFound, choosing: true))
    await engine.settled()
    #expect(walk.choice == nil)
    #expect(walk.outcome?.kind == .inLogbook)
    #expect(try sentDives().flatMap { $0 } == ["perdix dive 0", "perdix dive 1"])
  }

  /// What `ios-1`'s build kept still loads: the dives it sent for their original stay out, and so
  /// does a held dive its diver did not choose.
  @Test func progressFromAnEarlierBuildLoads() async throws {
    let session = try await session()
    // 0 lacked, 1 held and not chosen, 2 held and sent for its original.
    let dives = listedPerdixDives(3)
    try pairPerdix(session, fingerprint: nil)
    let record = DiveComputerRecord(identity: F.perdix).id
    try downloads(session).choose([], declined: [uuid(dives[1])], of: record)
    try downloads(session).sentForOriginal([uuid(dives[2])], of: record)
    server.holdInLogbook([], withoutOriginal: [uuid(dives[1]): UUID(), uuid(dives[2]): UUID()])
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(session)
    engine.start(F.perdixFound, choosing: false)
    await engine.settled()
    #expect(link.catchUps == [[]])
    #expect(try sentDives().flatMap { $0 } == ["perdix dive 0"])
  }

  @Test func aConnectionToAComputerAwaitingItsQuestionTakesNoHeldDive() async throws {
    let session = try await session()
    try computers(session).save(
      DiveComputerRecord(identity: F.perdix, peripheral: F.perdixFound.id))
    let dives = listedPerdixDives(1)
    server.holdInLogbook([], withoutOriginal: [uuid(dives[0]): UUID()])
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(dives), dives)]
    let engine = engine(session)
    watcher.send(.connected(F.perdixFound.id))
    await engine.settled()
    #expect(link.downloads == 0)
    #expect(server.atOnce.isEmpty)
  }

  /// The download's notification tells a held dive the import changed as updated, and one it
  /// left unchanged not at all.
  @Test(arguments: ["modified", "unchanged"])
  func aHeldDiveTheImportChangedIsToldAsUpdated(_ outcome: String) async throws {
    let session = try await session()
    let dives = listedPerdixDives(2)
    try pairPerdix(session, fingerprint: dives[1].fingerprint)
    let holding = UUID()
    server.holdInLogbook([], withoutOriginal: [uuid(dives[0]): holding])
    server.applyAtOnce(rows: [(outcome, "2026-10-24T09:14:07+03:00")], dives: [0: holding])
    let new = [dives[0]]
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(new), new)]
    let engine = engine(session)
    engine.start(F.perdixFound, choosing: false)
    await engine.settled()
    if outcome == "modified" {
      #expect(notifier.posted.map(\.title) == ["1 dive updated"])
      #expect(notifier.posted.first?.target == .dive(holding))
      #expect(notifier.posted.first?.passive == true)
    } else {
      #expect(notifier.posted.isEmpty)
    }
    // Answered either way, so it is not taken for its original again.
    #expect(downloads(session).allSentForOriginal() == [uuid(dives[0])])
  }

  /// A walk keeps on disk which of its dives it took for their original, as an ended process
  /// leaves it for the next launch's archive, and its archive says so.
  @Test func aWalkKeepsWhatItTookForTheOriginalAndItsArchiveSaysSo() async throws {
    let session = try await session()
    // The archive waits on the phone.
    server.answerAtOnce { _ in .json(#"{"detail":"Busy"}"#, status: 503) }
    let dives = listedPerdixDives(2)
    try pairPerdix(session, fingerprint: dives[1].fingerprint)
    let holding = UUID()
    server.holdInLogbook([], withoutOriginal: [uuid(dives[0]): holding])
    let new = [dives[0]]
    link.scripts = [FakeDiveComputerLink.script(F.perdix, listing: listing(new), new)]
    link.holdBeforeEnd = true
    let engine = engine(session)
    let walk = try #require(engine.start(F.perdixFound, choosing: false))
    await until { walk.divesDownloaded == 1 }
    #expect(downloads(session).walks().first?.updating == [uuid(dives[0]): holding])
    link.release()
    await engine.settled()
    #expect(downloads(session).archives().first?.updating == [uuid(dives[0]): holding])
  }
}
