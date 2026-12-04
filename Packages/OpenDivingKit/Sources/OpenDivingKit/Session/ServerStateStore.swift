import Foundation

/// Everything the phone keeps about one server, as one thing: the refresh token and each
/// account's connect-link token in the ``SecretStore``, the remembered account, a directory under Application Support that other
/// features write into — the map's tiles among them — its place on the saved list, and
/// when it was last used, the build it last said it runs, whether it last said it edits the
/// Commons and whether the diver's own sign-out stands there.
/// ``forget(_:)`` is the only call that removes them all, so no feature needs a forget path of
/// its own.
///
/// Inside the server's directory each account the phone has loaded there has one of its own,
/// ``directory(for:account:)``, for what belongs to that account rather than to the server —
/// the check-in sheet among them — since a sign-in to the same server can be another account.
/// Beside them a pointer names the
/// account last loaded, ``lastAccount(for:)``, which outlives a sign-out so that a signed-out
/// phone still knows whose stores to show.
public struct ServerStateStore: Sendable {
  private let root: URL
  private let secrets: any SecretStore
  private let activeOrigin: any ActiveOriginStore

  /// `root` is the app's Application Support directory, or a temporary one in a test.
  public init(root: URL, secrets: any SecretStore, activeOrigin: any ActiveOriginStore) {
    self.root = root
    self.secrets = secrets
    self.activeOrigin = activeOrigin
  }

  /// The server's own directory. Not created here; a feature that writes creates it.
  public func directory(for origin: ServerOrigin) -> URL {
    root.appendingPathComponent("Servers", isDirectory: true)
      .appendingPathComponent(origin.slug, isDirectory: true)
  }

  /// An account's own directory inside the server's: `Servers/<slug>/Accounts/<user uuid>/`.
  /// Not created here; a feature that writes creates it. ``forget(_:)`` removes it with the
  /// server's; ending a session leaves it.
  public func directory(for origin: ServerOrigin, account: UUID) -> URL {
    directory(for: origin).appendingPathComponent("Accounts", isDirectory: true)
      .appendingPathComponent(account.uuidString.lowercased(), isDirectory: true)
  }

  /// The app's Application Support directory, for what belongs to the phone alone.
  var applicationSupport: URL { root }

  /// The dive computers paired with the phone, which belong to no server. Not created here.
  var diveComputersDirectory: URL { Self.diveComputersDirectory(root: root) }

  static func diveComputersDirectory(root: URL) -> URL {
    root.appendingPathComponent("DiveComputers", isDirectory: true)
  }

  /// Every server's directory the phone keeps.
  func serverDirectories() -> [URL] {
    Self.contents(root.appendingPathComponent("Servers", isDirectory: true))
  }

  /// Every account's directory, on every server the phone keeps one for.
  func accountDirectories() -> [URL] {
    serverDirectories().flatMap {
      Self.contents($0.appendingPathComponent("Accounts", isDirectory: true))
    }
  }

  private static func contents(_ url: URL) -> [URL] {
    (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
  }

  /// The account `loadAccount()` last read from this server, signed in or not since; nil
  /// before one has loaded.
  public func lastAccount(for origin: ServerOrigin) -> UUID? {
    guard let data = try? Data(contentsOf: lastAccountFile(for: origin)) else { return nil }
    return (try? APICoding.decoder().decode(LastAccount.self, from: data))?.userUuid
  }

  /// What the dive form needs of `account` when no `GET /user` can be read — signed out, or
  /// offline before the account loads: its units and its hidden fields, as last read.
  public func formSettings(for origin: ServerOrigin, account: UUID) -> AccountFormSettings? {
    guard let data = try? Data(contentsOf: formSettingsFile(for: origin, account: account))
    else { return nil }
    return try? APICoding.decoder().decode(AccountFormSettings.self, from: data)
  }

  /// Points the server's last-account pointer at `user` and keeps its form settings in its
  /// directory. Written when the account has been read, never at sign-in, whose answer names
  /// no account.
  func rememberLastAccount(_ user: UserRead, for origin: ServerOrigin) throws {
    try write(
      AccountFormSettings(
        units: user.unitPreferences, diveFormHiddenFields: user.diveFormHiddenFields),
      to: formSettingsFile(for: origin, account: user.uuid))
    try write(LastAccount(userUuid: user.uuid), to: lastAccountFile(for: origin))
  }

  private func lastAccountFile(for origin: ServerOrigin) -> URL {
    directory(for: origin).appendingPathComponent("last-account.json", isDirectory: false)
  }

  private func formSettingsFile(for origin: ServerOrigin, account: UUID) -> URL {
    directory(for: origin, account: account)
      .appendingPathComponent("form-settings.json", isDirectory: false)
  }

  private struct LastAccount: Codable {
    let userUuid: UUID
  }

  private func write(_ value: some Encodable, to file: URL) throws {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try APICoding.encoder().encode(value).write(to: file, options: .atomic)
  }

  /// The account the session last read from the server, kept beside the directory rather than
  /// in it so that ending a session can drop it and leave the directory alone. It names the
  /// session's own account, so a new session drops it before its first read.
  func userFile(for origin: ServerOrigin) -> URL {
    root.appendingPathComponent("Accounts", isDirectory: true)
      .appendingPathComponent(origin.slug + ".json", isDirectory: false)
  }

  public func rememberedUser(for origin: ServerOrigin) -> UserRead? {
    guard let data = try? Data(contentsOf: userFile(for: origin)) else { return nil }
    return try? APICoding.decoder().decode(UserRead.self, from: data)
  }

  func remember(_ user: UserRead, for origin: ServerOrigin) throws {
    try write(user, to: userFile(for: origin))
  }

  func forgetUser(for origin: ServerOrigin) throws {
    try removeIfPresent(userFile(for: origin))
  }

  /// A session ended, by sign-out or by the server refusing it: the tokens — the session's and
  /// every account's connect link — and the account go; the directory, the last-account pointer and the active-origin pointer stay.
  func endSession(for origin: ServerOrigin) throws {
    try secrets.removeSecret(for: origin.description)
    try removeIfPresent(userFile(for: origin))
    for account in accounts(on: origin) {
      if connectLinkToken(for: origin, account: account) != nil {
        try secrets.removeSecret(for: Self.connectLinkKey(origin, account))
      }
      try removeRetiredInviteLinkToken(for: origin, account: account)
    }
  }

  /// Points the phone at the server with the session a launch was handed, for the ``Session``
  /// built next to find. Whatever session the server had here ends first: the token can be
  /// another account's.
  public func start(_ signIn: LaunchSignIn) throws {
    try endSession(for: signIn.origin)
    try secrets.setSecret(signIn.refreshToken, for: signIn.origin.description)
    activeOrigin.save(signIn.origin)
  }

  /// The account's connect-link token, a bearer credential, kept as a secret while the account's
  /// cache keeps the rest of the link.
  func connectLinkToken(for origin: ServerOrigin, account: UUID) -> String? {
    try? secrets.secret(for: Self.connectLinkKey(origin, account))
  }

  /// Keeps `token`, or removes the one kept when it is nil. The account's directory is made
  /// first, since it is what ending the session finds the token by.
  func setConnectLinkToken(_ token: String?, for origin: ServerOrigin, account: UUID) throws {
    let key = Self.connectLinkKey(origin, account)
    guard let token else { return try secrets.removeSecret(for: key) }
    try FileManager.default.createDirectory(
      at: directory(for: origin, account: account), withIntermediateDirectories: true)
    try secrets.setSecret(token, for: key)
  }

  /// Removes the token a build before connect links kept under the invite link's name, which
  /// nothing reads now.
  func removeRetiredInviteLinkToken(for origin: ServerOrigin, account: UUID) throws {
    try secrets.removeSecret(
      for: "\(origin.description) invite-link \(account.uuidString.lowercased())")
  }

  /// Keyed by account as well as server: two accounts on one server each have a link.
  private static func connectLinkKey(_ origin: ServerOrigin, _ account: UUID) -> String {
    "\(origin.description) connect-link \(account.uuidString.lowercased())"
  }

  /// The accounts with a directory on `origin`.
  private func accounts(on origin: ServerOrigin) -> [UUID] {
    let accounts = directory(for: origin).appendingPathComponent("Accounts", isDirectory: true)
    let names =
      (try? FileManager.default.contentsOfDirectory(
        at: accounts, includingPropertiesForKeys: nil)) ?? []
    return names.compactMap { UUID(uuidString: $0.lastPathComponent) }
  }

  /// Removes the tokens, the remembered account and the directory — every account's directory
  /// and the last-account pointer with it — takes the server off the saved list, drops when it
  /// was last used, what it runs, whether it edits the Commons and the diver's sign-out, and clears the active-origin pointer when it names this
  /// server. Needs no server, so a server that is gone can still be forgotten.
  public func forget(_ origin: ServerOrigin) throws {
    try endSession(for: origin)
    try removeIfPresent(directory(for: origin))
    let saved = savedServers()
    if saved.contains(origin) {
      try write(saved.filter { $0 != origin }, to: savedServersFile)
    }
    try setRow(Date?.none, for: origin, in: lastUsedFile)
    try setRow(HealthRead?.none, for: origin, in: healthFile)
    try setRow(Bool?.none, for: origin, in: commonsPrimaryFile)
    try setRow(Bool?.none, for: origin, in: diverSignedOutFile)
    if activeOrigin.load() == origin {
      activeOrigin.save(nil)
    }
  }

  /// Every server the phone has been pointed at and not forgotten since, in the order each was
  /// first chosen. A directory's name cannot be read back to its origin, so the list is kept
  /// on its own.
  public func savedServers() -> [ServerOrigin] {
    guard let data = try? Data(contentsOf: savedServersFile) else { return [] }
    return (try? APICoding.decoder().decode([ServerOrigin].self, from: data)) ?? []
  }

  /// Adds `origin` to the end of the saved list, unless it is on it.
  func save(_ origin: ServerOrigin) throws {
    let saved = savedServers()
    guard !saved.contains(origin) else { return }
    try write(saved + [origin], to: savedServersFile)
  }

  private var savedServersFile: URL {
    root.appendingPathComponent("saved-servers.json", isDirectory: false)
  }

  /// When the app was last pointed at the server: the launch or the choice that made it
  /// active, or the moment another was chosen over it. Nil for a server last used by a build
  /// that did not keep it.
  public func lastUsed(_ origin: ServerOrigin) -> Date? {
    (table(lastUsedFile) as [String: Date])[origin.description]
  }

  func markUsed(_ origin: ServerOrigin, at date: Date) throws {
    try setRow(date, for: origin, in: lastUsedFile)
  }

  /// The build the server last said it runs, shown until it answers again.
  public func health(_ origin: ServerOrigin) -> HealthRead? {
    (table(healthFile) as [String: HealthRead])[origin.description]
  }

  func rememberHealth(_ health: HealthRead, for origin: ServerOrigin) throws {
    try setRow(health, for: origin, in: healthFile)
  }

  /// Whether the server last said it edits the Commons, offered until it answers again; nil
  /// for a server whose config has not said.
  public func commonsPrimary(_ origin: ServerOrigin) -> Bool? {
    (table(commonsPrimaryFile) as [String: Bool])[origin.description]
  }

  func rememberCommonsPrimary(_ commonsPrimary: Bool?, for origin: ServerOrigin) throws {
    try setRow(commonsPrimary, for: origin, in: commonsPrimaryFile)
  }

  /// Whether the diver's own sign-out, or deleting the account, stands for the server: set by
  /// either, cleared by the next sign-in there, and kept across launches so that the passkey
  /// sheet does not come up by itself for the account the diver just left.
  public func diverSignedOut(_ origin: ServerOrigin) -> Bool {
    (table(diverSignedOutFile) as [String: Bool])[origin.description] == true
  }

  func setDiverSignedOut(_ signedOut: Bool, for origin: ServerOrigin) throws {
    try setRow(signedOut ? true : nil, for: origin, in: diverSignedOutFile)
  }

  /// Whether `account` answered the offer to add a passkey on this phone, either way. Kept in
  /// the account's directory, so it goes with the account's other state.
  public func answeredPasskeyOffer(for origin: ServerOrigin, account: UUID) -> Bool {
    exists(passkeyOfferFile(for: origin, account: account))
  }

  func rememberPasskeyOfferAnswered(for origin: ServerOrigin, account: UUID) throws {
    try write(true, to: passkeyOfferFile(for: origin, account: account))
  }

  private func passkeyOfferFile(for origin: ServerOrigin, account: UUID) -> URL {
    directory(for: origin, account: account)
      .appendingPathComponent("passkey-offer-answered.json", isDirectory: false)
  }

  private var diverSignedOutFile: URL {
    root.appendingPathComponent("server-signed-out.json", isDirectory: false)
  }

  private var lastUsedFile: URL {
    root.appendingPathComponent("server-last-used.json", isDirectory: false)
  }

  private var healthFile: URL {
    root.appendingPathComponent("server-health.json", isDirectory: false)
  }

  private var commonsPrimaryFile: URL {
    root.appendingPathComponent("server-commons-primary.json", isDirectory: false)
  }

  /// A file of one value per server, kept beside the saved list rather than in each server's
  /// directory, so that writing one creates no directory for a server nothing else is kept for.
  private func table<Value: Decodable>(_ file: URL) -> [String: Value] {
    guard let data = try? Data(contentsOf: file) else { return [:] }
    return (try? APICoding.decoder().decode([String: Value].self, from: data)) ?? [:]
  }

  /// Sets the server's value in `file`, or removes it when `value` is nil.
  private func setRow<Value: Codable>(_ value: Value?, for origin: ServerOrigin, in file: URL)
    throws
  {
    var rows: [String: Value] = table(file)
    guard rows[origin.description] != nil || value != nil else { return }
    rows[origin.description] = value
    try write(rows, to: file)
  }

  /// Whether the phone holds anything for this server: a token, a remembered account, a
  /// directory or a place on the saved list.
  public func hasState(_ origin: ServerOrigin) -> Bool {
    hasRefreshToken(origin) || exists(userFile(for: origin)) || exists(directory(for: origin))
      || savedServers().contains(origin)
  }

  func hasRefreshToken(_ origin: ServerOrigin) -> Bool {
    ((try? secrets.secret(for: origin.description)) ?? nil) != nil
  }

  private func exists(_ url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path)
  }

  private func removeIfPresent(_ url: URL) throws {
    guard exists(url) else { return }
    try FileManager.default.removeItem(at: url)
  }
}
