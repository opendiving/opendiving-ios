import Foundation

/// A connect link on the flagship, opened while the app is on another server or on none: the
/// diver is asked whether to use the flagship to open it there, the browser being the other
/// answer. The flagship alone is offered, being on every phone's list already, so a link never
/// points the app at a server the diver did not choose.
public struct FlagshipOffer: Hashable, Sendable {
  public let token: String
  /// The session's state when the link came: the server the app is on, if any, and whether the
  /// phone is signed in there, where switching leaves it signed in.
  public let state: Session.State
  /// The link, for the browser.
  public let url: URL

  public init(token: String, state: Session.State, url: URL) {
    self.token = token
    self.state = state
    self.url = url
  }

  /// What opens on the flagship.
  public var screen: AppLink.Screen { .connect(token: token) }

  public var title: String {
    state == .noServer ? "Use \(Self.host)?" : "Switch to \(Self.host)?"
  }

  /// The button that takes the offer up, under ``title``.
  public var acceptButton: String {
    state == .noServer ? "Use" : "Switch"
  }

  public var sentence: String {
    let start = "This connect link is for \(ServerOrigin.flagship), and the app is on"
    return switch state {
    case .noServer: "\(start) no server."
    case .signingIn(let current): "\(start) \(current)."
    case .signedIn(let current): "\(start) \(current), where you stay signed in."
    }
  }

  public static let switchButton = "Switch to \(host)"

  private static let host = ServerOrigin.flagship.host
}
