/// *Preferences*' units, in the web's words.
public enum UnitsText {
  /// A quick choice's name.
  public static func label(_ system: UnitSystem) -> String {
    switch system {
    case .metric: "Metric"
    case .imperial: "Imperial"
    }
  }

  /// The units a quick choice sets, in the order the families are listed.
  public static func summary(_ system: UnitSystem) -> String {
    switch system {
    case .metric: "m · bar · L · kg · °C"
    case .imperial: "ft · psi · ft³ · lb · °F"
    }
  }

  /// What the quick choices read as when the families differ.
  public static let custom = "Custom"

  /// A family's row.
  public static func label(_ family: UnitFamily) -> String {
    switch family {
    case .depth: "Depth and distance"
    case .pressure: "Pressure"
    case .volume: "Gas volume"
    case .weight: "Weight"
    case .temperature: "Temperature"
    }
  }

  /// A family's system, as its row offers it.
  public static func label(_ system: UnitSystem, of family: UnitFamily) -> String {
    switch (family, system) {
    case (.depth, .metric): "Meters"
    case (.depth, .imperial): "Feet"
    case (.pressure, .metric): "Bar"
    case (.pressure, .imperial): "PSI"
    case (.volume, .metric): "Liters"
    case (.volume, .imperial): "Cu ft"
    case (.weight, .metric): "Kilograms"
    case (.weight, .imperial): "Pounds"
    case (.temperature, .metric): "°C"
    case (.temperature, .imperial): "°F"
    }
  }

  public static let description =
    "Applies throughout the app, on every device you sign in from. Depth also controls"
    + " visibility, altitude and distance. Gas volume controls gas totals and RMV. SAC follows"
    + " pressure."

  public static let storedDescription =
    "Your dives and exports stay in metric. Cylinder water capacity stays in liters; cubic-foot"
    + " cylinder ratings need a working pressure."

  public static let entryDescription =
    "While logging a dive you can switch individual fields — depth, pressure, weight and the"
    + " rest — without changing this. Those choices are remembered on this phone only, and"
    + " affect what you type in, not what you read back."

  /// Under the units sheet a long press on a field's unit toggle opens.
  public static let toggleSheetDescription =
    "Your account's units, as Preferences sets them on every device you sign in from. Saving"
    + " also switches every field you switched on this phone back to them."
}
