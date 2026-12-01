import Foundation
import Observation

/// The units a record sheet's measured boxes take — the account's, or the diver's override on
/// this phone, which every form open shares — and the toggle beside each.
@MainActor
@Observable
public final class RecordEntryUnits {
  @ObservationIgnored private let session: Session
  @ObservationIgnored private let hub: EntryUnitsHub
  @ObservationIgnored private let openedAccount: UnitPreferences

  public init(session: Session) {
    self.session = session
    hub = .current(session)
    openedAccount =
      AccountFormSettings.current(session, account: AccountStores.current(session)?.account)?
      .units ?? .metric
  }

  public var entry: EntryUnits { hub.entry }

  /// The account's units: as the session holds the account, so a change saved while the sheet
  /// is open reaches it, or as the sheet found them.
  public var account: UnitPreferences { session.user?.unitPreferences ?? openedAccount }

  public func units(_ measure: Measure) -> UnitSystem {
    entry.units(measure, account: account)
  }

  /// Flips `measure` and keeps the choice.
  public func toggle(_ measure: Measure) {
    hub.toggle(measure, account: account)
  }

  /// A stored metric value as the box shows it in `units`: rounded as the web's number input
  /// shows it, empty for none.
  public static func text(_ metric: Double?, _ measure: Measure, _ units: UnitSystem) -> String {
    guard let metric else { return "" }
    return NumberText.plain(NumberText.round(measure.toDisplay(metric, units), decimals: 2))
  }

  /// A value set from outside the box as the fewest decimals that still store it: a preset's
  /// 206.84 bar reads 3000 psi, where ``text(_:_:_:)`` would read 2999.96.
  public static func filledText(_ metric: Double?, _ measure: Measure, _ units: UnitSystem)
    -> String
  {
    guard let metric else { return "" }
    let shown = measure.toDisplay(metric, units)
    for decimals in 0..<2 {
      let figure = NumberText.round(shown, decimals: decimals)
      if measure.fromDisplay(figure, units) == metric { return NumberText.plain(figure) }
    }
    return text(metric, measure, units)
  }

  /// What a box's text stores: nil for an empty box, the metric value of a number, and a
  /// sentence for text that is not one.
  public static func value(_ text: String, _ measure: Measure, _ units: UnitSystem)
    -> Result<Double?, EntryText>
  {
    guard !text.trimmedOfWhitespace.isEmpty else { return .success(nil) }
    guard let number = DecimalEntry.parse(text) else {
      return .failure(EntryText(message: DecimalEntry.message(text) ?? "Enter a number."))
    }
    return .success(measure.fromDisplay(number, units))
  }
}

/// A box whose text is not a number, and the sentence under it.
public struct EntryText: Error, Hashable, Sendable {
  public let message: String
}
