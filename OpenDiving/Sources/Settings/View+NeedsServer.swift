import OpenDivingKit
import SwiftUI

extension View {
  /// A control only the server can carry out, disabled while the phone has no route to it.
  func needsServer() -> some View {
    modifier(NeedsServer())
  }

  /// A row action, off while another is under way or the phone has no route to the server.
  func actionEnabled(_ isEnabled: Bool) -> some View {
    disabled(!isEnabled).needsServer()
  }
}

private struct NeedsServer: ViewModifier {
  @Environment(Session.self) private var session

  func body(content: Content) -> some View {
    content.disabled(!session.hasRoute)
  }
}
