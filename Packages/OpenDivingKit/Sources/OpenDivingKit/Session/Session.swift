import Foundation
import Observation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// The app's one session: which server it is pointed at, whether it is signed in there, the
/// account and the people table. The root injects one; every view reads it from the
/// environment and none constructs its own.
///
/// A cold start is derived from the active-origin pointer and the ``SecretStore`` alone: no
/// pointer is ``State/noServer``, a pointer with no refresh token ``State/signingIn(_:)``, and
/// a pointer with one ``State/signedIn(_:)`` — which then wants ``resume()``.
@MainActor
@Observable
public final class Session {
  public enum State: Hashable, Sendable {
    case noServer
    case signingIn(ServerOrigin)
    case signedIn(ServerOrigin)

    public var origin: ServerOrigin? {
      switch self {
      case .noServer: nil
      case .signingIn(let origin), .signedIn(let origin): origin
      }
    }
  }

  /// What redeeming a code or a link led to. Only ``signedIn`` started a session. An address
  /// with no account comes with the offer ``completeSignUp(_:name:username:)`` redeems; an
  /// account scheduled for deletion with the offer ``restore(_:)`` redeems, which is never
  /// redeemed without the diver asking.
  public enum SignInOutcome: Hashable, Sendable {
    case signedIn
    case onboardingRequired(email: String?, name: String?, offer: OnboardingOffer?)
    case deletionPending(email: String?, purgeAfter: DiveTimestamp?, restore: RestoreOffer?)
  }

  /// How a session the diver started in the app began.
  public enum SignInMeans: Hashable, Sendable {
    case passkey
    /// A code, a link, a sign-up, or a restore, whichever way its offer came: an account a
    /// passkey restored has one.
    case email
  }

  public private(set) var state: State
  /// Whether ``loadAccount()`` has read the account in this session since ``state`` last
  /// changed, whichever caller ran it. Until it has, a signed-in session knows its account only
  /// as it last read it, and after a sign-in not at all — a sign-in's answer names none — so
  /// nothing that writes to the server on an account's behalf should run.
  public private(set) var accountLoaded = false
  /// Whether a route is believed to exist, as what the screens offer draws it: kept current by
  /// ``followRouteChanges()``.
  public private(set) var hasRoute: Bool
  /// The account, as last read from the server or remembered from the last time it was.
  public private(set) var user: UserRead? = nil
  /// How many times ``user`` has been read from the server, so what waits on the next read sees
  /// one that changed nothing.
  private(set) var accountReads = 0
  /// Everyone a dive, a trip, a course or a card can name, by uuid.
  public private(set) var people: [UUID: PersonRead] = [:]
  /// The active server as it last answered ``validate(_:)``.
  public private(set) var server: ServerInfo? = nil
  /// When ``server`` was answered.
  @ObservationIgnored private var serverAnsweredAt: Date?
  /// Whether the active server said it edits the Commons when it last answered, in this
  /// launch or any before: what ``isCommonsPrimary`` reads until ``server`` is answered.
  private var lastSaidCommonsPrimary = false
  /// The servers ``validate(_:)`` is asking, for a card that shows it is updating.
  public private(set) var validating: Set<ServerOrigin> = []
  /// Why ``validate(_:)`` last failed for a server, until it next answers.
  public private(set) var validationFailures: [ServerOrigin: String] = [:]
  /// The active server's client; nil with no server.
  public private(set) var client: APIClient? = nil
  /// Every server the phone has been pointed at and not forgotten since, the active one among
  /// them, in the order each was first chosen.
  public private(set) var savedServers: [ServerOrigin] = []

  /// How the active server's session began in this launch; nil for one the launch found, and in
  /// every state but signed in.
  public private(set) var signedInWith: SignInMeans?

  /// What the build brings to a passkey; nil where it names no host.
  public let passkeyAssociation: PasskeyAssociation?

  /// The account's units, family by family; metric until the account is known.
  public var units: UnitPreferences { user?.unitPreferences ?? .metric }

  /// Every client this session builds sends through it.
  @ObservationIgnored public let requests = RequestActivity()

  @ObservationIgnored private let transport: any HTTPTransport
  @ObservationIgnored private let secrets: any SecretStore
  @ObservationIgnored private let activeOrigin: any ActiveOriginStore
  @ObservationIgnored private let userAgent: UserAgent
  @ObservationIgnored private let now: () -> Date
  @ObservationIgnored public let store: ServerStateStore
  /// Keeps the app running while work that must not be cut off finishes: a token rotating, a
  /// queue flushing.
  @ObservationIgnored public nonisolated let background: any BackgroundExecution
  /// Whether a route is believed to exist, and the moments worth trying again.
  @ObservationIgnored public nonisolated let connectivity: any Connectivity
  /// Bumped on every change of ``state``, so a load that began before one cannot land after it.
  @ObservationIgnored private var stateGeneration = 0
  @ObservationIgnored private var mapTiles: MapTileStore?
  /// The active server's ``validate(_:)`` that screens and page heads are waiting on, which
  /// none of them cancels by leaving.
  @ObservationIgnored private var serverInfoAsk:
    (origin: ServerOrigin, task: Task<ServerInfo?, Never>)?

  /// The device's session. `configuration` is the app target's, carrying what Linux's
  /// Foundation cannot express; `applicationSupport` is where per-server state is kept.
  public convenience init(
    configuration: URLSessionConfiguration,
    secrets: any SecretStore,
    activeOrigin: any ActiveOriginStore,
    background: any BackgroundExecution,
    connectivity: any Connectivity = AlwaysReachable(),
    applicationSupport: URL,
    userAgent: UserAgent,
    passkeyAssociation: PasskeyAssociation? = nil
  ) {
    self.init(
      transport: URLSessionTransport(configuration: configuration), secrets: secrets,
      activeOrigin: activeOrigin, background: background, connectivity: connectivity,
      applicationSupport: applicationSupport, userAgent: userAgent,
      passkeyAssociation: passkeyAssociation)
  }

  /// `now` stands in for the clock that marks a server used, in a test.
  public init(
    transport: any HTTPTransport,
    secrets: any SecretStore,
    activeOrigin: any ActiveOriginStore,
    background: any BackgroundExecution,
    connectivity: any Connectivity = AlwaysReachable(),
    applicationSupport: URL,
    userAgent: UserAgent,
    passkeyAssociation: PasskeyAssociation? = nil,
    accessToken: String? = nil,
    now: @escaping () -> Date = { Date() }
  ) {
    self.passkeyAssociation = passkeyAssociation
    self.transport = CountingTransport(base: transport, activity: requests)
    self.secrets = secrets
    self.activeOrigin = activeOrigin
    self.background = background
    self.connectivity = connectivity
    hasRoute = connectivity.isRouteAvailable
    self.userAgent = userAgent
    self.now = now
    store = ServerStateStore(root: applicationSupport, secrets: secrets, activeOrigin: activeOrigin)
    CheckinSheetStore.removeServerSheets(store: store)
    state = .noServer
    if let origin = activeOrigin.load() {
      // The active server of an install from before the list was kept.
      try? store.save(origin)
      client = makeClient(origin, accessToken: accessToken)
      enter(origin)
      try? store.markUsed(origin, at: now())
    }
    savedServers = store.savedServers()
  }

  /// The phone has no route now, as a routed read finds it. Read in a view, it follows
  /// ``hasRoute`` too, so what it decides comes and goes with the route.
  var isWithoutRoute: Bool {
    _ = hasRoute
    return !connectivity.isRouteAvailable
  }

  /// Keeps ``hasRoute`` current, until the calling task is cancelled.
  public func followRouteChanges() async {
    // Subscribed before the route is read, so no change falls between the two.
    let changes = connectivity.routeChanges()
    hasRoute = connectivity.isRouteAvailable
    for await available in changes { hasRoute = available }
  }

  // MARK: - Servers

  /// Asks `origin` whether it is an OpenDiving instance, and what it runs. Waits out the
  /// Local Network prompt rather than failing before it is answered, through the app's
  /// configuration.
  public func validate(_ origin: ServerOrigin) async throws -> ServerInfo {
    let checker: APIClient
    if let client, client.origin == origin {
      checker = client
    } else {
      checker = makeClient(origin)
    }
    validating.insert(origin)
    validationFailures[origin] = nil
    defer { validating.remove(origin) }
    let info: ServerInfo
    do {
      info = try await checker.instance()
    } catch let error as CancellationError {
      throw error
    } catch {
      validationFailures[origin] = ServerProblem(APIError(error), origin: origin).message
      throw error
    }
    if state.origin == origin {
      server = info
      serverAnsweredAt = now()
    }
    // Only a saved server's answer is kept: a typed one may never be chosen.
    if store.savedServers().contains(origin) {
      try? store.rememberCommonsPrimary(info.config.commonsPrimary, for: origin)
      if let health = info.health { try? store.rememberHealth(health, for: origin) }
    }
    return info
  }

  /// Points the app at `origin` and saves it, signed in there when the phone still holds a
  /// session for it, and marks both it and the server it leaves as used now. The previous
  /// server keeps its session and everything else stored for it.
  public func select(_ origin: ServerOrigin, info: ServerInfo? = nil) {
    let used = now()
    if let left = state.origin, left != origin {
      try? store.markUsed(left, at: used)
    }
    activeOrigin.save(origin)
    try? store.save(origin)
    try? store.markUsed(origin, at: used)
    if let health = info?.health { try? store.rememberHealth(health, for: origin) }
    if let info { try? store.rememberCommonsPrimary(info.config.commonsPrimary, for: origin) }
    savedServers = store.savedServers()
    replaceClient(with: makeClient(origin))
    server = info
    serverAnsweredAt = info.map { _ in now() }
    user = nil
    people = [:]
    enter(origin)
  }

  /// The active server's card: the build it runs, as it last answered ``validate(_:)`` in this
  /// launch or any before, and whether it is being asked again.
  public var serverCard: ServerCardContent? {
    state.origin.map { card(for: $0) }
  }

  /// `origin`'s card, from what this session or the phone last heard from it.
  public func card(for origin: ServerOrigin, answered: ServerInfo? = nil) -> ServerCardContent {
    let live = answered ?? (state.origin == origin ? server : nil)
    return ServerCardContent(
      origin: origin, health: live?.health ?? store.health(origin),
      isUpdating: validating.contains(origin), updateFailure: validationFailures[origin])
  }

  /// How long the active server's answer stands before ``loadServerInfo()`` asks again: long
  /// enough that the screen a *Continue* lands on does not repeat what it just asked.
  public static let serverInfoFreshness: TimeInterval = 60

  /// Asks the active server again what it runs, unless it answered within
  /// ``serverInfoFreshness``; a failure leaves the build it last reported.
  public func loadServerInfo() async {
    guard let origin = state.origin, !isFresh(origin) else { return }
    _ = await askServerInfo(origin)
  }

  /// How long ``followServerInfo()`` waits to ask again, doubling to ``serverInfoLongestPause``.
  @ObservationIgnored var serverInfoRetryDelay = Duration.seconds(15)
  static let serverInfoLongestPause = Duration.seconds(300)

  /// ``loadServerInfo()`` for a screen that offers what the answer allows, which would otherwise
  /// go without it until a relaunch: while the active server has not answered in this launch,
  /// a failed ask, or no route to make one, waits ``serverInfoRetryDelay``, doubling, or until a
  /// route appears, and asks again. Ends once the server has answered or the calling task is
  /// cancelled.
  public func followServerInfo() async {
    var pause = serverInfoRetryDelay
    while !Task.isCancelled, let origin = state.origin {
      let appearances = connectivity.routeAppearances
      if connectivity.isRouteAvailable {
        await loadServerInfo()
        if server?.origin == origin { return }
      }
      // Subscribed before the count is read again, so no appearance falls between the two.
      let moments = connectivity.moments()
      guard connectivity.routeAppearances == appearances else { continue }
      await wait(pause, orUntilARouteIn: moments)
      pause = min(pause * 2, Self.serverInfoLongestPause)
    }
  }

  private func wait(_ pause: Duration, orUntilARouteIn moments: AsyncStream<ConnectivityMoment>)
    async
  {
    await withTaskGroup(of: Bool.self) { group in
      group.addTask {
        try? await Task.sleep(for: pause)
        return true
      }
      group.addTask {
        for await moment in moments where moment == .routeAppeared { return true }
        // A connectivity whose moments end has no route to report; the pause still ends.
        return false
      }
      while let ended = await group.next(), !ended {}
      group.cancelAll()
    }
  }

  private func isFresh(_ origin: ServerOrigin) -> Bool {
    guard server?.origin == origin, let answeredAt = serverAnsweredAt else { return false }
    return now().timeIntervalSince(answeredAt) < Self.serverInfoFreshness
  }

  /// The active server's answer, joining an ask already on its way. Nil when it cannot be had,
  /// or when a ``validate(_:)`` of somebody else's is already asking.
  private func askServerInfo(_ origin: ServerOrigin) async -> ServerInfo? {
    if let ask = serverInfoAsk, ask.origin == origin { return await ask.task.value }
    guard !validating.contains(origin) else { return nil }
    let task = Task { try? await self.validate(origin) }
    serverInfoAsk = (origin, task)
    let info = await task.value
    if serverInfoAsk?.origin == origin { serverInfoAsk = nil }
    return info
  }

  /// Whether the phone holds anything for `origin` that ``forget(_:)`` would remove.
  public func hasState(_ origin: ServerOrigin) -> Bool {
    store.hasState(origin)
  }

  /// Whether the phone holds a session for `origin`, active or not.
  public func isSignedIn(to origin: ServerOrigin) -> Bool {
    store.hasRefreshToken(origin)
  }

  /// The account signed in to `origin`, as last read; nil when signed out there or before
  /// one has loaded.
  public func account(on origin: ServerOrigin) -> UserRead? {
    state.origin == origin ? user : store.rememberedUser(for: origin)
  }

  /// Removes everything kept for `origin` — the token, the remembered account, the
  /// per-server directory — and, when it is the active server, leaves no server active. Asks
  /// nothing of the server; a sign-out first is the caller's.
  public func forget(_ origin: ServerOrigin) throws {
    defer { savedServers = store.savedServers() }
    try store.forget(origin)
    guard state.origin == origin else { return }
    replaceClient(with: nil)
    server = nil
    lastSaidCommonsPrimary = false
    user = nil
    people = [:]
    transition(to: .noServer)
  }

  // MARK: - Signing in and out

  /// Mails a sign-in link and code to `email`; the answer names the request the code belongs
  /// to. `via` is the token of the connect link the sign-in started from.
  public func requestCode(email: String, via: String? = nil) async throws -> UUID {
    try await requireClient().requestEmailCode(email: email, via: via).requestId
  }

  /// Redeems a code. On ``SignInOutcome/signedIn`` the session is signed in, and
  /// ``loadAccount()`` is what fetches the account and the people table.
  public func verifyCode(requestID: UUID, code: String) async throws -> SignInOutcome {
    let client = try requireClient()
    return try signInOutcome(
      try await client.verifyEmailCode(requestID: requestID, code: code), from: client,
      by: .email)
  }

  /// Redeems a sign-in link's token, as ``verifyCode(requestID:code:)`` redeems a code. Nothing
  /// asks first whether the link is still good, as the web's page does against a mail scanner
  /// fetching it: only a tap hands a link to the app.
  public func verifyLink(token: String) async throws -> SignInOutcome {
    let client = try requireClient()
    return try signInOutcome(
      try await client.verifyEmailLink(token: token), from: client, by: .email)
  }

  /// `POST /auth/passkey/options` on the active server.
  public func passkeySignInOptions() async throws -> PasskeySignInOptions {
    try await requireClient().passkeySignInOptions()
  }

  /// Redeems an assertion for the options' flow, as ``verifyCode(requestID:code:)`` redeems a
  /// code: signed in, or an account scheduled for deletion with its offer.
  public func verifyPasskey(flowID: String, credential: PasskeyCredential) async throws
    -> SignInOutcome
  {
    let client = try requireClient()
    return try signInOutcome(
      try await client.verifyPasskeySignIn(flowID: flowID, credential: credential), from: client,
      by: .passkey)
  }

  /// Creates the account `offer` was made for and signs in to it, as an authenticated code
  /// does. A refusal is the API's sentence, and changes nothing.
  public func completeSignUp(_ offer: OnboardingOffer, name: String, username: String)
    async throws
  {
    let client = try requireClient()
    let outcome = try await client.completeProfile(
      ProfileCompletionRequest(onboardingToken: offer.token, name: name, username: username))
    guard outcome.status == "authenticated" else {
      throw APIError.unreadableResponse("Unknown sign-up outcome \"\(outcome.status)\"")
    }
    startSession(on: client.origin, by: .email)
  }

  private func signInOutcome(
    _ outcome: AuthOutcome, from client: APIClient, by means: SignInMeans
  ) throws -> SignInOutcome {
    switch outcome.status {
    case "authenticated":
      startSession(on: client.origin, by: means)
      return .signedIn
    case "onboarding_required":
      return .onboardingRequired(
        email: outcome.email, name: outcome.name,
        offer: outcome.onboardingToken.map(OnboardingOffer.init(token:)))
    case "deletion_pending":
      return .deletionPending(
        email: outcome.email, purgeAfter: outcome.purgeAfter,
        restore: outcome.restoreToken.map(RestoreOffer.init(token:)))
    default:
      throw APIError.unreadableResponse("Unknown sign-in outcome \"\(outcome.status)\"")
    }
  }

  /// Brings back an account scheduled for deletion and signs in to it, as an authenticated code
  /// does: ``loadAccount()`` is what fetches the account. A refused offer is the API's
  /// sentence, and changes nothing.
  public func restore(_ offer: RestoreOffer) async throws {
    let client = try requireClient()
    let outcome = try await client.restoreAccount(offer)
    guard outcome.status == "authenticated" else {
      throw APIError.unreadableResponse("Unknown restore outcome \"\(outcome.status)\"")
    }
    startSession(on: client.origin, by: .email)
  }

  /// `DELETE /user`, then the session on this server ends as a sign-out ends it: the token and
  /// the remembered account go, and the server's directory — the writes waiting to sync, the
  /// check-in sheet, the copies kept for offline — stays for a restore to find, until the
  /// server is forgotten. A direct call, online only: with no route nothing is sent and nothing
  /// changes, and a refusal changes nothing either.
  public func deleteAccount() async throws -> AccountDeletionRead {
    let client = try routedClient()
    let deletion = try await client.deleteAccount()
    endSession(on: client.origin)
    return deletion
  }

  /// A cold start's refresh, then the account and the people table, as signing in loads
  /// them. A refused refresh signs out; one that never reached the server keeps the session
  /// and throws.
  public func resume() async throws {
    try await requireClient().refreshSession()
    try await loadAccount()
  }

  /// `GET /user` and every page of `GET /people`, then the server's last-account pointer and
  /// the account's form settings, then ``accountLoaded``. Returns quietly, storing nothing,
  /// when the session changed while it ran.
  public func loadAccount() async throws {
    let client = try requireClient()
    let generation = stateGeneration
    let user = try await client.currentUser()
    let people = try await APIClient.allPages { page, perPage in
      try await client.people(page: page, itemsPerPage: perPage)
    }
    guard take(user, readBy: client, at: generation) else { return }
    self.people = Dictionary(people.map { ($0.uuid, $0) }) { first, _ in first }
    accountLoaded = true
    if let stores = AccountStores.current(self) {
      stores.cache.removeRetiredInvitations()
      try? store.removeRetiredInviteLinkToken(for: stores.origin, account: stores.account)
    }
  }

  /// Every page of `GET /people` again, after a write to a person landed. A failure leaves the
  /// table as it was; a session that changed while it ran stores nothing.
  public func refreshPeople() async {
    guard let client = try? requireClient() else { return }
    let generation = stateGeneration
    guard
      let people = try? await APIClient.allPages({ page, perPage in
        try await client.people(page: page, itemsPerPage: perPage)
      }),
      generation == stateGeneration, state == .signedIn(client.origin)
    else { return }
    self.people = Dictionary(people.map { ($0.uuid, $0) }) { first, _ in first }
  }

  /// `GET /user` alone, after a settings write or while a settings screen shows: the account
  /// is stored as ``loadAccount()`` stores it, and nothing when the session changed while it
  /// ran. Before the account has loaded in this session it is ``loadAccount()`` itself, which
  /// is what makes the account known. Fails at once with ``APIError/noRoute`` without a route.
  public func reloadAccount() async throws {
    let client = try routedClient()
    guard accountLoaded else { return try await loadAccount() }
    let generation = stateGeneration
    let user = try await client.currentUser()
    _ = take(user, readBy: client, at: generation)
  }

  /// Revokes the session on the server, then forgets the token and the account here. An
  /// offline phone cannot sign out: a failure that never reached the server, or any error but
  /// a refused session, changes nothing. The per-server directory stays.
  public func signOut() async throws {
    try await signOut(of: requireClient().origin)
  }

  /// ``signOut()`` for any server the phone holds a session for, the active one or another.
  public func signOut(of origin: ServerOrigin) async throws {
    let client: APIClient
    if let active = self.client, active.origin == origin {
      client = active
    } else {
      client = makeClient(origin)
    }
    try await client.signOut()
    endSession(on: origin)
  }

  // MARK: - Lookups

  public func person(_ uuid: UUID) -> PersonRead? {
    people[uuid]
  }

  /// The active server's client, or ``APIError/signedOut`` with none.
  public func requireClient() throws -> APIClient {
    guard let client else { throw APIError.signedOut }
    return client
  }

  /// ``requireClient()`` for a read a screen starts on its own, which fails at once with
  /// ``APIError/noRoute`` while the phone believes it has no route rather than waiting a
  /// minute for one; the screen reads again when ``Connectivity/moments()`` says one appeared.
  /// Every settings call goes through it too, the writes the diver asks for included, so one
  /// that starts with no route saves nothing; the controls are disabled while ``hasRoute`` is
  /// false.
  public func routedClient() throws -> APIClient {
    let client = try requireClient()
    guard connectivity.isRouteAvailable else { throw APIError.noRoute }
    return client
  }

  // MARK: - Map tiles

  /// The active server's map tiles; nil with no server.
  public func mapTileStore() -> MapTileStore? {
    guard let client else { return nil }
    if let mapTiles, mapTiles.client === client { return mapTiles }
    let tiles = MapTileStore(
      client: client,
      directory: store.directory(for: client.origin)
        .appendingPathComponent("MapTiles", isDirectory: true),
      language: Locale.preferredLanguages.first)
    mapTiles = tiles
    return tiles
  }

  /// The active server's config, asked for when it has not answered since launch — or when it
  /// draws tiles but had no credit for them yet, which it learns from its renderer after it
  /// starts. Asked again no sooner than ``serverInfoFreshness`` after an answer, and once for
  /// every page head and screen waiting at the same time. Nil when it cannot be had.
  public func mapConfig() async -> InstanceConfigRead? {
    if let config = server?.config, config.mapTiles != true || config.mapAttribution != nil {
      return config
    }
    guard let origin = state.origin else { return nil }
    if isFresh(origin) { return server?.config }
    return await askServerInfo(origin)?.config
  }

  // MARK: - OpenDiving Commons

  /// Whether the active server edits the Commons, so that proposing is offered at all: as it
  /// answered in this launch, or until it does — offline among them — as it last answered in
  /// any before; never for a server that has not said.
  public var isCommonsPrimary: Bool {
    guard let server else { return lastSaidCommonsPrimary }
    return server.config.commonsPrimary == true
  }

  // MARK: - Passkeys

  /// Whether signing in, adding and the offer show a passkey: on the server the build's
  /// associated domain names, and nowhere else.
  public var offersPasskeys: Bool {
    PasskeyAssociation.isOffered(buildHost: passkeyAssociation?.host, on: state)
  }

  /// The system's ceremony, where a passkey is offered.
  public var passkeyCeremony: (any PasskeyCeremony)? {
    offersPasskeys ? passkeyAssociation?.ceremony : nil
  }

  /// The kind of device, as iOS names it and the `User-Agent` carries it: what a passkey made
  /// here is named, as a browser on the same phone names one.
  public var deviceKind: String { userAgent.model }

  // MARK: - Experimental features

  /// Whether the active server switches on the experimental feature `name`: only once it has
  /// answered, and only where its config lists the name or `all`. A config that does not say
  /// reads as off.
  public func isExperimentalFeatureOn(_ name: String) -> Bool {
    guard let features = server?.config.experimentalFeatures else { return false }
    return features.contains(name) || features.contains("all")
  }

  // MARK: - Internals

  /// The one place the session takes the account a server answered, and keeps it as a
  /// relaunch and the signed-out dive form read it. False, storing nothing, when the session
  /// changed after `generation` was read.
  private func take(_ user: UserRead, readBy client: APIClient, at generation: Int) -> Bool {
    guard generation == stateGeneration, state == .signedIn(client.origin) else { return false }
    self.user = user
    accountReads += 1
    try? store.remember(user, for: client.origin)
    try? store.rememberLastAccount(user, for: client.origin)
    return true
  }

  private func enter(_ origin: ServerOrigin) {
    lastSaidCommonsPrimary = store.commonsPrimary(origin) == true
    if store.hasRefreshToken(origin) {
      user = store.rememberedUser(for: origin)
      transition(to: .signedIn(origin))
    } else {
      transition(to: .signingIn(origin))
    }
  }

  /// A sign-in completed in the app: the diver's sign-out there no longer stands.
  private func startSession(on origin: ServerOrigin, by means: SignInMeans) {
    try? store.setDiverSignedOut(false, for: origin)
    // The new token's account is unknown until its load: an account remembered from before
    // would name the stores another account's token reads under.
    try? store.forgetUser(for: origin)
    user = nil
    people = [:]
    transition(to: .signedIn(origin))
    signedInWith = means
  }

  private func endSession(on origin: ServerOrigin) {
    try? store.endSession(for: origin)
    guard state.origin == origin else { return }
    user = nil
    people = [:]
    transition(to: .signingIn(origin))
  }

  /// Every change of ``state`` goes through here — and so does selecting the server already
  /// active, which drops the account the same way — so no load from before it counts.
  private func transition(to new: State) {
    state = new
    stateGeneration += 1
    accountLoaded = false
    signedInWith = nil
  }

  /// Every client the session lets go of goes through here, and has its requests cut off.
  private func replaceClient(with new: APIClient?) {
    client?.cancelAll()
    client = new
  }

  private func makeClient(_ origin: ServerOrigin, accessToken: String? = nil) -> APIClient {
    APIClient(
      origin: origin, transport: transport, secrets: secrets, background: background,
      userAgent: userAgent, accessToken: accessToken
    ) { [weak self] in
      await self?.endSession(on: origin)
    }
  }
}
