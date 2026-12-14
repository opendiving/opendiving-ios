import Foundation
import Observation

/// The *Dive Computers* screen's model, over the engine, its link and the phone's paired
/// computers: idle → scanning, once the diver asks to pair one → the walk the diver starts,
/// through its phases to finished, with an outcome.
///
/// **A computer new to the account asks which dives to download**, once its list is read:
/// all of those the logbook lacks or holds without the computer's original download, some chosen
/// from the list, or only future ones. The list is also *Choose dives to download*, on a
/// computer's page and after a download that took nothing.
///
/// **A walk a connection starts is shown as the diver's is**, from its start or from the
/// model's, if it is already in flight, to its outcome — unless the diver's own walk is held for
/// its outcome, which it does not replace until the next scan would. A tap on another computer's page still ends it with
/// what it kept and starts the diver's, as the engine has it.
///
/// **The paired computers are listed in the account's order**, each with the line its state
/// gives (``status(_:)``), and reordered on the server where it keeps one and there is a route.
/// A computer paired beside exactly one other asks *Which computer comes first?*, and its dives
/// wait for the answer.
///
/// **No route is needed**: a download on a boat is the point. What is needed is Bluetooth and an
/// account to keep the dives for.
///
/// **A connection pairs the computer**, for every server: its record is saved once the computer
/// is identified, so it is listed while the first download runs.
///
/// **The watch yields and follows**: a scan that sees a paired computer under another identifier
/// moves its record's hint there, the watch's request with it. While the screen scans, the watch
/// logs what each computer advertises.
///
/// **Dives held for a time zone are asked about** when the screen opens, the question the screen
/// asks after a walk, and the answer sends them on.
@MainActor
@Observable
public final class DiveComputerModel {
  public enum Phase: Hashable, Sendable {
    case idle, scanning, connecting, choosingDives, downloading, askingTimeZone, finished
  }

  public typealias Outcome = DiveComputerWalk.Outcome

  /// What a paired computer's page draws of the diver's walk.
  public enum PageWalk: Hashable, Sendable {
    /// No walk of this computer to show: the download buttons alone.
    case none
    /// A walk of this computer in flight, whose sections stand in for the buttons.
    case running
    /// A finished walk of this computer: its outcome's sentence above the buttons, which stay,
    /// the page's own *Choose dives to download* standing for the outcome's.
    case finished(Outcome)
  }

  /// One computer the scan found, as its row shows it.
  public struct Row: Hashable, Sendable, Identifiable {
    public let computer: FoundComputer
    /// *Shearwater Perdix 3*.
    public let title: String
    /// *Serial D9772626 · Last downloaded 12 October*, once the phone remembers it; the serial
    /// alone where the advertised name carries one.
    public let subtitle: String?
    /// The record of the paired computer this is, where the phone remembers it.
    public let recordID: String?

    public var id: UUID { computer.id }
  }

  /// One computer the phone remembers, as *Paired Computers* shows it.
  public struct Paired: Hashable, Sendable, Identifiable {
    public let record: DiveComputerRecord
    public let title: String
    /// The scan's row while the computer is advertising.
    public let row: Row?

    public var id: String { record.id }
  }

  /// *Which computer comes first?*, for a computer paired beside exactly one other.
  public struct OrderQuestion: Hashable, Sendable {
    /// The computer just paired.
    public let record: DiveComputerRecord
    /// *Shearwater Perdix 3*.
    public let other: String
    public let otherSerial: String
  }

  public private(set) var availability = DiveComputerAvailability.unknown
  private var scanPhase = Phase.idle
  /// The walk the diver started here, or the one a connection started that the model saw run,
  /// kept for its outcome until the next scan.
  public private(set) var walk: DiveComputerWalk?
  /// The computers the latest scan found, newest-seen first.
  public private(set) var rows: [Row] = []
  /// The phone's paired computers in the account's order, those it has not placed after by
  /// title, with this account's downloads.
  public private(set) var paired: [Paired] = []
  /// The diver asked to pair a computer: the screen looks for one while Bluetooth is on.
  public private(set) var searching = false
  /// The question a computer just paired waits for, until it is answered.
  public private(set) var orderQuestion: OrderQuestion?
  /// An answer to ``orderQuestion`` is on its way.
  public private(set) var answeringOrder = false
  /// Whether iOS has asked the diver about notifications; nil until known.
  private var notificationsAsked: Bool?
  /// Why nothing may start, other than Bluetooth: no account to keep the dives for yet.
  public private(set) var refusal: String?
  /// The diver put the question about held dives aside for this visit.
  private var heldDismissed = false
  /// The fingerprints the diver has chosen from the list so far.
  public private(set) var chosen: Set<Data> = []

  public var phase: Phase {
    if askingHeld { return .askingTimeZone }
    guard let walk else { return scanPhase }
    switch walk.phase {
    case .connecting: return .connecting
    case .choosingDives: return .choosingDives
    case .downloading: return .downloading
    case .askingTimeZone: return .askingTimeZone
    case .finished: return .finished
    }
  }

  /// The question asked of dives a walk nobody watched held for a zone: shown while no walk of
  /// the diver's is in flight.
  private var askingHeld: Bool {
    !heldDismissed && !engine.held.isEmpty && walk?.isBusy != true
  }

  /// The computer being downloaded, once it identified itself.
  public var identity: DiveComputerIdentity? { walk?.identity }
  public var divesDownloaded: Int { walk?.divesDownloaded ?? 0 }
  /// libdivecomputer's progress up to 1, where the family reports it; else, after a listing, the
  /// dives downloaded over those the listing said the walk takes, as ``downloadingText`` counts
  /// them.
  /// Never below ``startingProgress``.
  public var progress: Double? { walk?.progress }
  /// The least of the bar, so a long first dive does not read as a download that has not begun.
  public static let startingProgress = DiveComputerWalk.startingProgress
  /// The walk's count, once the computer listed its entries.
  public var listing: DiveComputerListing? { walk?.listing }
  /// The computer last said it was busy with another app.
  public var computerBusy: Bool { walk?.computerBusy ?? false }
  /// Another app's handshake broke a transfer since the walk started or last delivered a dive.
  public var otherAppHandshaking: Bool { walk?.otherAppHandshaking ?? false }
  /// The computer dropped the link, and the walk waits for it to come back.
  public var linkLost: Bool { walk?.linkLost ?? false }
  /// The listing counts from the stored fingerprint, rather than the whole computer.
  public var listedFromFingerprint: Bool { walk?.listedFromFingerprint ?? false }
  public var outcome: Outcome? { askingHeld ? nil : walk?.outcome }
  /// The zone the time-zone question offers first: the watch's where the walk or the held dives
  /// reported one, else the phone's.
  public var suggestedZone: TimeZone {
    if askingHeld { return engine.held.first?.watchZone ?? phoneZone }
    return walk?.suggestedZone ?? phoneZone
  }

  /// The computers found that are not paired.
  public var unpairedRows: [Row] { rows.filter { $0.recordID == nil } }

  /// What the screen shows above everything: Bluetooth's sentence, else ``refusal``.
  public var blocker: String? {
    switch availability {
    case .off: DiveComputerText.bluetoothOff
    case .refused: DiveComputerText.bluetoothRefused
    case .on, .unknown: refusal
    }
  }

  /// A download is in flight: from connecting to the time-zone question's answer.
  public var isBusy: Bool { walk?.isBusy ?? false }

  /// The walk in flight is the diver's, which a tap does not replace.
  private var diverBusy: Bool { walk.map { $0.watched && $0.isBusy } ?? false }

  /// *Downloading 2 of 3 new dives* while downloading after a listing, or *Downloading 2 of 41
  /// dives* where the walk takes dives the logbook holds, *Downloading dive 3* without one.
  public var downloadingText: String? {
    guard phase == .downloading else { return nil }
    return walk?.downloadingText
  }

  /// *About 4 minutes left*, while downloading where the walk can reckon it
  /// (``DiveComputerWalk/timeLeft(at:)``), and *Estimating time left…* until it can.
  public func timeLeftText(at date: Date) -> String? {
    guard phase == .downloading, let walk else { return nil }
    if let seconds = walk.timeLeft(at: date) { return DiveComputerText.timeLeft(seconds) }
    return walk.isEstimating(at: date) ? DiveComputerText.estimatingTimeLeft : nil
  }

  /// *3 new dives out of 11 on this computer*, or *11 dives on this computer* where the download
  /// set no fingerprint, or *41 dives to download out of 55 on this computer* where it takes dives
  /// the logbook holds: while downloading after a listing.
  public var countsText: String? {
    guard phase == .downloading, let listing else { return nil }
    if listing.catchUp > 0 {
      return DiveComputerText.toDownloadOnComputer(listing.newDives, of: listing.dives)
    }
    return listedFromFingerprint
      ? DiveComputerText.newOnComputer(listing.newDives, of: listing.dives)
      : DiveComputerText.onComputer(listing.dives)
  }

  /// While connecting: *Connecting* until the computer is identified, then *Reading* until the
  /// download starts.
  public var connectingText: String? {
    guard phase == .connecting else { return nil }
    return walk?.connectingText
  }

  /// While connecting or downloading, the walk's ``DiveComputerWalk/waitingText``.
  public var waitingText: String? {
    guard phase == .connecting || phase == .downloading else { return nil }
    return walk?.waitingText
  }

  @ObservationIgnored private let engine: DiveComputerEngine
  @ObservationIgnored private let phoneZone: TimeZone
  @ObservationIgnored private var scanTask: Task<Void, Never>?
  @ObservationIgnored private var seen: [FoundComputer] = []
  @ObservationIgnored private var lastComputer: FoundComputer?
  /// A walk nobody started stopped the scan, which starts again once it ends.
  @ObservationIgnored private var resumesScan = false
  /// The record a notification's tap came to ask about, until Bluetooth says whether its
  /// download can start.
  @ObservationIgnored private var asking: String?

  private var session: Session { engine.session }
  private var link: any DiveComputerLink { engine.link }
  private var pairedWatch: DiveComputerWatch? { engine.watch }

  /// `zone` is the phone's, which a test fixes.
  public init(engine: DiveComputerEngine, zone: TimeZone = .current) {
    self.engine = engine
    phoneZone = zone
    engine.reload()
    if let running = engine.walk, !running.watched { shows(running) }
    engine.pairingsChanged = { [weak self] in self?.rebuildRows() }
    engine.walkStarting = { [weak self] walk in
      guard let self, !walk.watched else { return }
      shows(walk)
      guard scanTask != nil else { return }
      stopScanning()
      resumesScan = true
    }
    engine.walkEnded = { [weak self] _ in
      guard let self else { return }
      rebuildRows()
      guard resumesScan, engine.walk == nil else { return }
      resumesScan = false
      startScanning()
    }
  }

  // MARK: - Scanning

  /// Follows Bluetooth's state until cancelled: scans while it is on and nothing else is going
  /// on, and stops when it goes.
  public func watch() async {
    rebuildRows()
    for await state in link.availability() {
      availability = state
      if state == .on {
        startAsking()
        if phase == .idle || phase == .scanning { startScanning() }
      } else {
        stopScanning()
      }
    }
  }

  /// *Pair a dive computer*: looks for computers nearby from now on, as long as the screen lasts.
  public func pair() {
    searching = true
    startScanning()
  }

  /// Starts a scan once the diver asked to pair, unless something refuses one.
  public func startScanning() {
    guard searching, availability == .on, !isBusy, !askingHeld, scanTask == nil, admits() else {
      return
    }
    // The diver's outcome gives way to the walk nobody started that it held back, and the scan
    // waits for that walk's end.
    if let running = engine.walk, !running.watched, running.isBusy {
      walk = nil
      shows(running)
      resumesScan = true
      return
    }
    scanPhase = .scanning
    walk = nil
    // A row is a computer this scan saw: one an earlier scan saw may since have gone, or been
    // given a new identifier by iOS, which a computer forgotten in the Settings app is.
    seen = []
    rebuildRows()
    let stream = link.scan()
    scanTask = Task { [weak self] in
      for await computer in stream {
        self?.found(computer)
      }
    }
    pairedWatch?.scanStarted()
  }

  /// The screen was left with the model's walk in flight: no scan starts at its end, with no
  /// screen to show what it finds.
  public func screenLeftMidDownload() {
    resumesScan = false
  }

  /// The app came back to the foreground: a scan in progress starts over, since what the diver
  /// did meanwhile, such as forgetting a computer in the Settings app, can leave a row whose
  /// identifier no longer reaches the computer.
  public func appBecameActive() {
    rebuildRows()
    guard phase == .scanning else { return }
    stopScanning()
    startScanning()
  }

  public func stopScanning() {
    scanTask?.cancel()
    scanTask = nil
    if scanPhase == .scanning { scanPhase = .idle }
    pairedWatch?.scanStopped()
  }

  private func found(_ computer: FoundComputer) {
    // A name carrying the serial names one computer, so the same name under another identifier
    // is that computer moved, and the row under the old one is stale.
    let serial = computer.advertisedSerial
    seen.removeAll {
      $0.id == computer.id
        || (serial != nil && $0.family == computer.family && $0.advertisedSerial == serial)
    }
    seen.insert(computer, at: 0)
    follow(computer)
    rebuildRows()
  }

  /// A paired computer whose name carries its serial, seen under another identifier than its
  /// record's: the hint moves there.
  private func follow(_ computer: FoundComputer) {
    guard let store = computers(), let family = computer.family,
      let serial = computer.advertisedSerial,
      let record = store.record(family: family, serial: serial), record.peripheral != computer.id,
      (try? store.follow(record, to: computer.id)) != nil
    else { return }
    pairedWatch?.refresh()
  }

  /// The found rows over what the phone remembers, and the paired computers over what the scan
  /// sees.
  private func rebuildRows() {
    let store = computers()
    rows = seen.map { computer in
      let record = store.flatMap { store in
        computer.family.flatMap { family in
          computer.advertisedSerial.flatMap { store.record(family: family, serial: $0) }
        } ?? store.record(peripheral: computer.id)
      }
      return Row(
        computer: computer, title: record?.title ?? computer.title,
        subtitle: DiveComputerText.subtitle(
          serial: record?.serial ?? computer.advertisedSerial,
          lastDownloaded: record?.lastDownloaded, in: phoneZone),
        recordID: record?.id)
    }
    let ordered = Self.ordered(store?.records() ?? [], by: engine.order ?? [])
    paired = ordered.map { record in
      Paired(record: record, title: record.title, row: rows.first { $0.recordID == record.id })
    }
    askOrder(store)
  }

  /// `records` by their place in the account's `order`, the ones it does not hold after, as they
  /// came.
  static func ordered(_ records: [DiveComputerRecord], by order: [DiveComputerRead])
    -> [DiveComputerRecord]
  {
    let places = Dictionary(
      order.map { (DiveComputerRead.fold($0.serial), $0.position) },
      uniquingKeysWith: { first, _ in first })
    return records.enumerated().sorted { a, b in
      let left = places[DiveComputerRead.fold(a.element.serial)] ?? Int.max
      let right = places[DiveComputerRead.fold(b.element.serial)] ?? Int.max
      return (left, a.offset) < (right, b.offset)
    }.map(\.element)
  }

  // MARK: - What the list shows

  /// `record`'s one line: the walk in flight of it, the dives it waits on, else its last
  /// download and its switch.
  public func status(_ record: DiveComputerRecord) -> String {
    DiveComputerStatus.line(
      record, walk: engine.walk, archives: engine.archives, held: engine.held, in: phoneZone)
  }

  /// *Allow notifications* is shown: a computer is paired, and iOS has not asked yet.
  public var offersNotifications: Bool { notificationsAsked == false && !paired.isEmpty }

  /// The screen came into view: the account's order is read, the question a computer waits for
  /// asked again, and whether iOS has asked about notifications found out.
  public func appeared() async {
    rebuildRows()
    await engine.readOrder()
    rebuildRows()
    // The read may settle what a computer waited for.
    engine.upload()
    notificationsAsked = await engine.notifier?.hasAsked()
  }

  /// *Allow notifications*: iOS's own question.
  public func allowNotifications() async {
    guard let notifier = engine.notifier else { return }
    await notifier.ask()
    notificationsAsked = true
  }

  // MARK: - The order

  /// The list can be reordered: more than one computer, the account's order read from a server
  /// that keeps one, and a route to send it over.
  public var canReorder: Bool {
    paired.count > 1 && engine.order != nil && session.connectivity.isRouteAvailable
  }

  /// The diver moved the computers at `source` to before `destination`, as a list's move gives
  /// them: the whole order goes to the server, with every serial it knows that the phone does
  /// not keeping its place.
  public func move(from source: [Int], to destination: Int) {
    guard canReorder, let order = engine.order else { return }
    var moved = paired
    let taken = source.sorted().map { moved[$0] }
    for index in source.sorted(by: >) { moved.remove(at: index) }
    moved.insert(contentsOf: taken, at: destination - source.count(where: { $0 < destination }))
    paired = moved
    let records = moved.map(\.record)
    let onPhone = Set(records.map { DiveComputerRead.fold($0.serial) })
    var known = order.map(\.serial)
    let held = Set(known.map(DiveComputerRead.fold))
    known += records.filter { !held.contains(DiveComputerRead.fold($0.serial)) }.map(\.serial)
    let slots = known.indices.filter { onPhone.contains(DiveComputerRead.fold(known[$0])) }
    for (slot, record) in zip(slots, records) { known[slot] = record.serial }
    Task {
      await engine.setOrder(known)
      rebuildRows()
    }
  }

  /// The answer to *Which computer comes first?*: sent as the order, and then the new
  /// computer's dives go up. Unsent, the question stands.
  public func answerOrder(newFirst: Bool) async {
    guard orderQuestion != nil, !answeringOrder else { return }
    answeringOrder = true
    defer { answeringOrder = false }
    // The two serials are the whole order only once the order is read: sent unread, they
    // would replace one nobody has seen.
    if engine.order == nil, !engine.orderRouteMissing { await engine.readOrder() }
    guard engine.order != nil || engine.orderRouteMissing else { return }
    rebuildRows()
    guard let question = orderQuestion else { return }
    let serials =
      newFirst
      ? [question.record.serial, question.otherSerial]
      : [question.otherSerial, question.record.serial]
    await engine.answerOrder(serials, for: question.record)
    rebuildRows()
  }

  /// The question the first computer that awaits it asks, while exactly one other is known.
  /// Where none or several are now, it no longer stands: with none there is nothing to order,
  /// and with several the new one goes last, where the list can move it.
  private func askOrder(_ store: DiveComputerStore?) {
    guard let store, let waiting = store.records().first(where: \.awaitsOrder) else {
      orderQuestion = nil
      return
    }
    let others = engine.otherComputers(than: waiting.serial, store: store)
    guard others.count == 1, let other = others.first else {
      orderQuestion = nil
      // None known may only be the order not read yet, whose computer may be the other one:
      // the dives keep waiting until a read says so.
      guard others.count > 1 || engine.order != nil || engine.orderRouteMissing else { return }
      Task { await engine.answerOrder(nil, for: waiting) }
      return
    }
    if let record = store.records().first(where: { DiveComputerRead.fold($0.serial) == other }) {
      orderQuestion = OrderQuestion(
        record: waiting, other: record.title, otherSerial: record.serial)
    } else if let read = engine.order?.first(where: {
      DiveComputerRead.fold($0.serial) == other
    }) {
      orderQuestion = OrderQuestion(record: waiting, other: read.title, otherSerial: read.serial)
    }
  }

  /// *Forget this dive computer*, from its page: removes it for every server, and nothing on any
  /// of them. A computer the scan still sees goes back among the found ones.
  ///
  /// A computer no recording names leaves the account's order too, where the server holds its
  /// serial alone.
  public func forget(_ record: DiveComputerRecord) {
    computers()?.forget(record)
    pairedWatch?.refresh()
    engine.refreshAwaiting()
    rebuildRows()
    let serial = DiveComputerRead.fold(record.serial)
    guard let order = engine.order,
      order.contains(where: { DiveComputerRead.fold($0.serial) == serial && $0.isUnlabelled })
    else { return }
    let rest = order.filter { DiveComputerRead.fold($0.serial) != serial }.map(\.serial)
    Task {
      await engine.setOrder(rest)
      rebuildRows()
    }
  }

  /// *Download automatically*, on `record`'s page: the watch holds a request for it, or not.
  public func setDownloadsAutomatically(_ on: Bool, for record: DiveComputerRecord) {
    guard let store = computers(),
      var saved = store.record(family: record.family, serial: record.serial)
    else { return }
    saved.downloadsAutomatically = on
    try? store.save(saved)
    pairedWatch?.refresh()
    engine.refreshAwaiting()
    rebuildRows()
  }

  /// The paired computer of this record id as the phone now remembers it.
  public func record(_ id: String) -> DiveComputerRecord? {
    paired.first { $0.id == id }?.record
  }

  // MARK: - Downloading

  /// Connects to the computer a row shows and downloads what is new on it.
  public func connect(_ row: Row) {
    start(row.computer, choosing: false)
  }

  /// *Download new dives*, or *Choose dives to download* or *Download all dives* with
  /// `choosing`, on a paired computer's page: opened under the identifier the phone last saw it
  /// under.
  /// Whether a download started.
  @discardableResult
  public func download(_ record: DiveComputerRecord, choosing: Bool) -> Bool {
    guard canDownload(record), let peripheral = record.peripheral else { return false }
    return start(link.computer(for: record, at: peripheral), choosing: choosing)
  }

  /// A tap on the notification that the computer of this record connected while it awaits its
  /// question: the diver's download of it starts once Bluetooth is on, and asks. Nothing where
  /// the question was answered since.
  public func ask(_ record: String) {
    asking = record
    startAsking()
  }

  private func startAsking() {
    guard let id = asking, availability == .on else { return }
    asking = nil
    rebuildRows()
    guard let record = record(id), record.awaitsQuestion, !isBusy else { return }
    download(record, choosing: false)
  }

  /// A paired computer that awaits its question connected while the diver looks at the screen:
  /// their download of it starts, and asks. Not over a download in flight, a question, or the
  /// outcome of a download the diver started, which a walk starting by itself would take away.
  func connectedAwaitingQuestion(_ record: DiveComputerRecord) -> Bool {
    guard !isBusy, !askingHeld, walk?.watched != true, engine.walk == nil else { return false }
    return download(record, choosing: false)
  }

  /// Whether a paired computer's page can start a download of it now.
  public func canDownload(_ record: DiveComputerRecord) -> Bool {
    record.peripheral != nil && !diverBusy && blocker == nil && availability == .on
  }

  /// What `record`'s page draws of the diver's walk.
  public func pageWalk(_ record: DiveComputerRecord) -> PageWalk {
    guard let walk, walk.isOf(record) else { return .none }
    if isBusy { return .running }
    if phase == .finished, let outcome { return .finished(outcome) }
    return .none
  }

  /// *Choose dives to download*, after a download that took nothing: the same computer again,
  /// its fingerprint set aside, to the list.
  public func chooseDives() {
    guard let lastComputer, offersChoosing else { return }
    start(lastComputer, choosing: true)
  }

  /// The outcome offers *Choose dives to download*: a download that took nothing, of a computer
  /// whose walk lists its dives.
  public var offersChoosing: Bool {
    guard outcome?.offersChoosing == true else { return false }
    let family = walk?.identity?.family ?? lastComputer?.family
    return family?.listsBeforeReading == true
  }

  /// A computer's page offers *Choose dives to download*: its walk lists its dives. Any other
  /// offers *Download all dives*.
  public func canChoose(_ record: DiveComputerRecord) -> Bool {
    record.family.listsBeforeReading
  }

  /// The outcome offers *Download all dives*: a download that took nothing, of a computer whose
  /// walk lists nothing before reading it.
  public var offersDownloadAll: Bool {
    guard outcome?.offersChoosing == true else { return false }
    let family = walk?.identity?.family ?? lastComputer?.family
    return family?.listsBeforeReading == false
  }

  /// *Download all dives*, after a download that took nothing: the same computer again, its
  /// fingerprint set aside, every dive taken.
  public func downloadAll() {
    guard let lastComputer, offersDownloadAll else { return }
    start(lastComputer, choosing: true)
  }

  // MARK: - Which dives to download

  /// What the walk asks before its first transfer: the question, or the list.
  public var choice: DownloadChoice? { phase == .choosingDives ? walk?.choice : nil }

  /// Beneath *Which dives do you want to download?* (``DownloadChoice/questionDetail``).
  public var questionDetail: String? { choice?.questionDetail }

  /// *Download all 12 dives*.
  public var downloadAllText: String? {
    choice.map { DiveComputerText.downloadAllListed($0.dives.count) }
  }

  /// *Download all N dives*: every dive the question counted.
  public func downloadAllListed() {
    guard let walk, let choice else { return }
    engine.choose(Set(choice.dives.map(\.fingerprint)), for: walk)
  }

  /// *Choose dives*: the list, nothing chosen.
  public func showList() {
    guard let walk else { return }
    chosen = []
    engine.showList(for: walk)
  }

  /// *Only future dives*: none of the computer's dives now, and its later ones from now on.
  public func onlyFutureDives() {
    guard let walk else { return }
    engine.choose([], for: walk)
  }

  /// The list's dive of `fingerprint` chosen, or no longer.
  public func toggle(_ fingerprint: Data) {
    if chosen.remove(fingerprint) == nil { chosen.insert(fingerprint) }
  }

  public func chooseAll() {
    chosen = Set(choice?.dives.map(\.fingerprint) ?? [])
  }

  public func chooseNone() {
    chosen = []
  }

  /// How many of the list's dives are chosen.
  public var chosenCount: Int { choice?.dives(in: chosen).count ?? 0 }

  /// Every dive of the list is chosen.
  public var choseAll: Bool {
    guard let choice, !choice.dives.isEmpty else { return false }
    return choice.dives.allSatisfy { chosen.contains($0.fingerprint) }
  }

  /// *3 of 12 dives chosen*, and *About 9 minutes to download* where the pace says.
  public var chosenText: String? {
    guard let choice else { return nil }
    let picked = choice.dives(in: chosen)
    var text = DiveComputerText.chosen(picked.count, of: choice.dives.count)
    if let seconds = choice.time(of: picked) {
      text += " · " + DiveComputerText.chosenTakes(seconds)
    }
    return text
  }

  /// The list's sections, each holding a dive, in the diver's units.
  public func choiceSections(units: UnitPreferences) -> [DownloadChoice.Section] {
    choice?.sections(chosen: chosen, units: units, phoneZone: phoneZone) ?? []
  }

  /// The list's confirmation: the chosen dives, newest first.
  public func downloadChosen() {
    guard let walk, let choice, !choice.dives(in: chosen).isEmpty else { return }
    engine.choose(chosen, for: walk)
  }

  /// Stops the walk between dives; the dives already downloaded go on to be imported. At the
  /// time-zone question, nothing is written, and the question about held dives is put aside.
  public func cancel() {
    if askingHeld {
      heldDismissed = true
      startScanning()
    } else if let walk {
      engine.cancel(walk)
    }
  }

  /// The diver's answer to *Which time zone were these dives in?*: for the walk's dives that
  /// logged no zone, or for the held dives the question was asked of.
  public func answerTimeZone(_ zone: TimeZone) {
    if askingHeld {
      engine.answerHeld(zone)
      startScanning()
    } else if let walk {
      engine.answerTimeZone(zone, for: walk)
    }
  }

  /// Done with the model: stops scanning and the walk in flight.
  public func close() {
    stopScanning()
    if let walk, walk.isBusy { engine.cancel(walk) }
  }

  /// Waits for the walks in flight and the upload after them.
  public func settled() async {
    await engine.settled()
  }

  @discardableResult
  private func start(_ computer: FoundComputer, choosing: Bool) -> Bool {
    guard !diverBusy, admits() else { return false }
    stopScanning()
    chosen = []
    guard let started = engine.start(computer, choosing: choosing) else {
      startScanning()
      return false
    }
    lastComputer = computer
    walk = started
    return true
  }

  /// A walk nobody started, which the screen draws as the diver's: never in place of the diver's
  /// own, whose outcome would be lost.
  private func shows(_ walk: DiveComputerWalk) {
    guard self.walk?.watched != true else { return }
    lastComputer = walk.computer
    self.walk = walk
  }

  /// Whether a download may start, saying why not in ``refusal``.
  private func admits() -> Bool {
    refusal = engine.keeping() == nil ? DiveComputerText.accountLoading : nil
    return refusal == nil
  }

  private func computers() -> DiveComputerStore? {
    guard let origin = session.state.origin, let account = engine.keeping()?.account else {
      return nil
    }
    return DiveComputerStore(store: session.store, origin: origin, account: account)
  }
}
