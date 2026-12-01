/// The account's system for every measurement family: the whole units setting, with no preset
/// beside it. *Metric* and *Imperial* are only the two values with every family alike.
public struct UnitPreferences: Sendable, Hashable, Codable {
  public var depth: UnitSystem
  public var pressure: UnitSystem
  public var volume: UnitSystem
  public var weight: UnitSystem
  public var temperature: UnitSystem

  public init(
    depth: UnitSystem, pressure: UnitSystem, volume: UnitSystem, weight: UnitSystem,
    temperature: UnitSystem
  ) {
    self.depth = depth
    self.pressure = pressure
    self.volume = volume
    self.weight = weight
    self.temperature = temperature
  }

  /// Every family in `system`.
  public init(all system: UnitSystem) {
    self.init(
      depth: system, pressure: system, volume: system, weight: system, temperature: system)
  }

  public static let metric = UnitPreferences(all: .metric)
  public static let imperial = UnitPreferences(all: .imperial)

  public subscript(family: UnitFamily) -> UnitSystem {
    get {
      switch family {
      case .depth: depth
      case .pressure: pressure
      case .volume: volume
      case .weight: weight
      case .temperature: temperature
      }
    }
    set {
      switch family {
      case .depth: depth = newValue
      case .pressure: pressure = newValue
      case .volume: volume = newValue
      case .weight: weight = newValue
      case .temperature: temperature = newValue
      }
    }
  }

  /// The system `measure` shows in.
  public func system(for measure: Measure) -> UnitSystem {
    self[measure.family]
  }

  /// The system every family shares, or nil where they differ — what Settings calls *Custom*.
  public var shared: UnitSystem? {
    UnitFamily.allCases.allSatisfy { self[$0] == depth } ? depth : nil
  }

  /// These preferences with `changes` laid over them.
  public func merging(_ changes: [UnitFamily: UnitSystem]) -> UnitPreferences {
    var merged = self
    for (family, system) in changes { merged[family] = system }
    return merged
  }

  /// Read family by family: a family missing, or holding a system this build does not know,
  /// reads as metric — the stored record has no CHECK, and a newer instance may add a system.
  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: UnitFamily.self)
    func read(_ family: UnitFamily) throws -> UnitSystem {
      try c.decodeIfPresent(String.self, forKey: family).flatMap(UnitSystem.init(rawValue:))
        ?? .metric
    }
    self.init(
      depth: try read(.depth), pressure: try read(.pressure), volume: try read(.volume),
      weight: try read(.weight), temperature: try read(.temperature))
  }

  public func encode(to encoder: any Encoder) throws {
    var c = encoder.container(keyedBy: UnitFamily.self)
    for family in UnitFamily.allCases { try c.encode(self[family], forKey: family) }
  }
}
