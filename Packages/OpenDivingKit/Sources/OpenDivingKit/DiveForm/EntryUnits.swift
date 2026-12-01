/// The units the diver types each measurement in on this phone, where they differ from the
/// account's: a diver who thinks in metres and rents an SPG reading psi flips pressure and
/// leaves the rest. The account's units stay the display authority everywhere else, and what
/// reaches the wire is metric either way. An override records the system itself ("my SPG
/// reads psi"), so an account that changes a family's system carries every dimension of it not
/// overridden.
public struct EntryUnits: Codable, Hashable, Sendable {
  /// Only the entry dimensions, and only where they differ from the account.
  public private(set) var overrides: [String: UnitSystem]

  public init() {
    overrides = [:]
  }

  /// The system `measure` is typed in, for an account whose units are `account`: the override,
  /// or the account's system for the measure's family.
  public func units(_ measure: Measure, account: UnitPreferences) -> UnitSystem {
    Self.key(measure).flatMap { overrides[$0] } ?? account.system(for: measure)
  }

  /// The toggle beside a measured field: flips that dimension to the other system, removing the
  /// override when that is the account's own. The lengths move together, since a diver who types
  /// depth in feet does not type visibility in metres.
  public mutating func toggle(_ measure: Measure, account: UnitPreferences) {
    guard Self.key(measure) != nil else { return }
    let next: UnitSystem = units(measure, account: account) == .metric ? .imperial : .metric
    let lengths: [Measure] = [.depth, .visibility, .altitude]
    for member in lengths.contains(measure) ? lengths : [measure] {
      guard let key = Self.key(member) else { continue }
      overrides[key] = next == account.system(for: member) ? nil : next
    }
  }

  /// A stored value read leniently: a dimension this build does not type into, or a system it
  /// does not know, is dropped and the rest kept.
  public init(from decoder: any Decoder) throws {
    let stored = try decoder.singleValueContainer().decode([String: String].self)
    let known = Set(Measure.entryDimensions.compactMap(Self.key))
    overrides = stored.compactMapValues(UnitSystem.init(rawValue:)).filter {
      known.contains($0.key)
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(overrides)
  }

  /// The web's key for an entry dimension, which is also what the file stores.
  static func key(_ measure: Measure) -> String? {
    switch measure {
    case .depth: "depth"
    case .temperature: "temperature"
    case .weight: "weight"
    case .pressure: "pressure"
    case .visibility: "visibility"
    case .altitude: "altitude"
    case .sac, .rmv, .gasVolume, .precipitation: nil
    }
  }
}
