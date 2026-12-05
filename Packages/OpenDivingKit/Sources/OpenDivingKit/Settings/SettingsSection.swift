/// One section of *Settings*, in the order the web's settings navigation lists them, each a row
/// on the list pushing its own screen. The web's *Check-in* is not one: the profile's *Cards*
/// edits it, from the sheet it prints on.
public enum SettingsSection: String, CaseIterable, Hashable, Sendable, Identifiable {
  case account
  case authentication
  case data
  case notifications
  case preferences

  public var id: Self { self }

  public var title: String {
    switch self {
    case .account: "Account"
    case .authentication: "Authentication"
    case .data: "Data"
    case .notifications: "Notifications"
    case .preferences: "Preferences"
    }
  }

  public var icon: Icon {
    switch self {
    case .account: .user
    case .authentication: .keyRound
    case .data: .hardDrive
    case .notifications: .bell
    case .preferences: .slidersHorizontal
    }
  }
}
