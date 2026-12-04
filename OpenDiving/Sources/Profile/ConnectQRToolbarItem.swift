import OpenDivingKit
import SwiftUI

/// The profile's QR button, apart from the bar's other buttons on a glass circle of its own, which
/// grows into the connect link's pane. It draws the code's icon rather than the system's symbol,
/// so the pane's copy of it is the same drawing.
struct ConnectQRToolbarItem: ToolbarContent {
  /// The pane's copy of the button stands in its place.
  let isCovered: Bool
  /// Where the button is drawn, in the window's space.
  let onFrame: (CGRect) -> Void
  let onOpen: () -> Void

  var body: some ToolbarContent {
    // The bar's shared glass would stay behind as the pane grows out of the button.
    if #available(iOS 26, *) {
      ToolbarItem(placement: .topBarTrailing) { button }
        .sharedBackgroundVisibility(.hidden)
    } else {
      ToolbarItem(placement: .topBarTrailing) { button }
    }
  }

  private var button: some View {
    Button(action: onOpen) {
      ConnectQRIcon()
        .frame(width: Self.iconSide, height: Self.iconSide)
    }
    .buttonStyle(MapRoundButtonStyle())
    .onGeometryChange(for: CGRect.self) {
      $0.frame(in: .global)
    } action: {
      onFrame($0)
    }
    .opacity(isCovered ? 0 : 1)
    .allowsHitTesting(!isCovered)
    .accessibilityLabel(ConnectLinkModel.showButton)
    .accessibilityHidden(isCovered)
  }

  /// The system's `qrcode` symbol's size in the bar.
  static let iconSide = 20.0
}
