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
  /// A refresh has ended since the sheet on screen was read without taking its place: skipped
  /// for want of a route, failed, or cut short.
  private var sheetOutlivedRefresh = false

  @ObservationIgnored private let session: Session

  public init(session: Session) {
    self.session = session
  }

  /// Whether a refresh can run; signed out, the view offers *Sign in to refresh* instead.
  public var isSignedIn: Bool {
    if case .signedIn = session.state { true } else { false }
  }

  /// When the sheet on screen was read: while the phone has no route, once a refresh has ended
  /// and left it there, and always signed out, with nothing to refresh it from. Nil while a
  /// refresh behind it is on its way with a route, so one that lands never flashes the line
  /// saying how old the sheet is.
  public var lastUpdated: Date? {
    guard let sheet, !isSignedIn || sheetOutlivedRefresh || session.isWithoutRoute else {
      return nil
    }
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

  /// Refreshes the sheet when signed in, keeping the cached one whole on any failure. With no
  /// route nothing is asked for: a kept sheet stands as it is, and without one the sheet says
  /// it needs a connection.
  public func refresh() async {
    guard isSignedIn, !isRefreshing else { return }
    guard session.connectivity.isRouteAvailable else {
      sheetOutlivedRefresh = true
      if sheet == nil { refreshError = APIError.noRoute.message }
      return
    }
    isRefreshing = true
    defer { isRefreshing = false }
    do {
      let refreshed = try await CheckinSheetStore.refresh(with: session)
      shownFrom = refreshed.store
      sheet = refreshed.sheet
      sheetOutlivedRefresh = false
      refreshError = nil
    } catch {
      sheetOutlivedRefresh = true
      // A refresh cut short has no outcome to report.
      guard !Task.isCancelled else { return }
      refreshError = (error as? APIError)?.message ?? String(describing: error)
    }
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
