import OpenDivingKit
import SwiftUI

/// The profile's QR button, apart from the bar's other buttons on a glass circle of its own, which
/// grows into the connect link's pane. It draws the code's icon rather than the system's symbol,
/// so the pane's copy of it is the same drawing.
struct ConnectQRToolbarItem: ToolbarContent {
  let morph: ConnectLinkMorph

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
    Button(action: morph.open) {
      ConnectQRIcon()
        .frame(width: Self.iconSide, height: Self.iconSide)
    }
    .buttonStyle(MapRoundButtonStyle())
    .accessibilityLabel(ConnectLinkModel.showButton)
    .growsConnectLinkPane(morph)
  }

  /// The system's `qrcode` symbol's size in the bar.
  static let iconSide = 20.0
}
