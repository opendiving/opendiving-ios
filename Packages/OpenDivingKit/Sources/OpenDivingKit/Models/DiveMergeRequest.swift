import Foundation

/// `POST /dives/merge`'s body: 2 to 100 of the diver's dives, in any order. Which survives is the
/// server's answer, not the request's.
public struct DiveMergeRequest: Codable, Hashable, Sendable {
  public let diveUuids: [UUID]

  public init(diveUuids: [UUID]) {
    self.diveUuids = diveUuids
  }

  private enum CodingKeys: String, CodingKey { case diveUuids }

  public init(from decoder: any Decoder) throws {
    diveUuids = try decoder.container(keyedBy: CodingKeys.self)
      .decode([UUID].self, forKey: .diveUuids)
  }

  /// The uuids in lowercase, as the server spells them.
  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(diveUuids.map { $0.uuidString.lowercased() }, forKey: .diveUuids)
  }
}
