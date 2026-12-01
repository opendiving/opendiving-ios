import Foundation

/// The web's check-in sheet as last refreshed from one server, kept on the phone so that it
/// reads at a counter with no signal and after the session has ended.
public struct CheckinSheet: Codable, Hashable, Sendable {
  public let name: String
  /// The account's depth family, kept here because sign-out drops the remembered account and
  /// the signed-out sheet still prints *Max depth* in it.
  public let depthUnits: UnitSystem
  public let details: CheckinDetailsRead
  public let totalDives: Int
  /// Metres.
  public let maxDepth: Double
  /// The newest dive's `start_time`, whose own calendar day is *Last dive*.
  public let lastDiveStart: DiveTimestamp?
  public let portrait: CheckinSheetFile?
  /// The server's order: newest `certified_on` first, dateless last.
  public let cards: [CheckinSheetCard]
  public let updatedAt: Date

  public init(
    name: String, depthUnits: UnitSystem, details: CheckinDetailsRead, totalDives: Int,
    maxDepth: Double, lastDiveStart: DiveTimestamp?, portrait: CheckinSheetFile?,
    cards: [CheckinSheetCard], updatedAt: Date
  ) {
    self.name = name
    self.depthUnits = depthUnits
    self.details = details
    self.totalDives = totalDives
    self.maxDepth = maxDepth
    self.lastDiveStart = lastDiveStart
    self.portrait = portrait
    self.cards = cards
    self.updatedAt = updatedAt
  }

  /// `units` is the key a sheet written when the account held one system kept it under, which
  /// was that system, and so its depth.
  enum CodingKeys: String, CodingKey {
    case name, details, totalDives, maxDepth, lastDiveStart, portrait, cards, updatedAt
    case depthUnits = "units"
  }
}
