import Foundation
import Observation

/// What the check-in sheet shows: the cached sheet of the account whose stores the session
/// names, refreshed on every visit to the profile's *Cards*. Signed out it reads the cache and
/// nothing else — it depends on the session only for whose sheet it is and whether a refresh
/// may run.
@MainActor
@Observable
public final class CheckinSheetModel {
  public private(set) var sheet: CheckinSheet?
  /// Where ``sheet`` was read, which its pictures are read from too.
  @ObservationIgnored private var shownFrom: CheckinSheetStore?
  public private(set) var isRefreshing = false
  /// Why the last refresh failed, shown under the *last updated* line; nil once one lands.
  public private(set) var refreshError: String?

  /// The portrait's menu on the sheet, which saves a change as it is chosen.
  public let portrait: PictureFieldModel

  /// The refresh under way, in a task of its own: the profile's *Cards* and the sheet's page share
  /// this model, and the push between them cancels the task of whichever asked first.
  @ObservationIgnored private var running: Task<Void, Never>?

  @ObservationIgnored private let session: Session

  public init(session: Session) {
    self.session = session
    portrait = PictureFieldModel(kind: .portrait, session: session)
  }

  /// Whether a refresh can run; signed out, the view offers *Sign in to refresh* instead.
  public var isSignedIn: Bool {
    if case .signedIn = session.state { true } else { false }
  }

  /// When the sheet on screen was read, said only where nothing can refresh it: while the phone
  /// has no route, and always signed out. Online, a refresh behind it lands or says why it failed.
  public var lastUpdated: Date? {
    guard let sheet, !isSignedIn || session.isWithoutRoute else { return nil }
    return sheet.updatedAt
  }

  public var content: CheckinSheetContent? {
    sheet.map { CheckinSheetContent($0, today: CalendarDate.today()) }
  }

  /// Reads the cached sheet of the account whose stores the session names.
  public func load() {
    shownFrom = AccountStores.current(session)?.checkinSheet
    sheet = shownFrom?.load()
  }

  /// Refreshes the sheet when signed in, keeping the cached one whole on any failure; a call
  /// while one is under way waits for that one, which no caller's cancellation cuts short. With
  /// no route nothing is asked for: a kept sheet stands as it is, and without one the sheet says
  /// it needs a connection.
  public func refresh() async {
    guard isSignedIn else { return }
    if let running {
      await running.value
      return
    }
    guard session.connectivity.isRouteAvailable else {
      if sheet == nil { refreshError = APIError.noRoute.message }
      return
    }
    let read = Task {
      await self.read()
      self.running = nil
    }
    running = read
    await read.value
  }

  private func read() async {
    isRefreshing = true
    defer { isRefreshing = false }
    do {
      let refreshed = try await CheckinSheetStore.refresh(with: session)
      shownFrom = refreshed.store
      sheet = refreshed.sheet
      refreshError = nil
    } catch is CancellationError {
      // The app left this server; the kept sheet stands.
    } catch let error as APIError {
      refreshError = error.message
    } catch {
      refreshError = error.localizedDescription
    }
  }

  /// Puts the portrait the server now names into the kept sheet and shows it, rather than reading
  /// the whole sheet again for one picture; the menu then reads that version from the kept sheet,
  /// which ends the edit's stand-in. A portrait that could not be fetched shows at the next
  /// refresh.
  public func portraitSaved() async {
    if let store = AccountStores.current(session)?.checkinSheet,
      let client = try? session.routedClient()
    {
      try? await store.replacePortrait(version: session.user?.portraitSha256, using: client)
    }
    load()
    await portrait.loadStored()
  }

  /// Refreshes the sheet each time a route appears, until the calling task is cancelled.
  public func followRoute() async {
    await session.connectivity.eachRouteAppearance { await refresh() }
  }

  /// A cached picture's bytes.
  public func data(for file: CheckinSheetFile) -> Data? {
    shownFrom?.data(for: file)
  }
}
