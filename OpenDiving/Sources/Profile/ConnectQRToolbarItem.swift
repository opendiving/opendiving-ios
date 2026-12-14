import OpenDivingKit
import SwiftUI

/// The profile's QR button, apart from the bar's other buttons on a glass circle, which grows into
/// the connect link's pane. It draws the code's icon rather than the system's symbol, so the pane's
/// copy of it is the same drawing.
struct ConnectQRToolbarItem: ToolbarContent {
  let morph: ConnectLinkMorph

  var body: some ToolbarContent {
    if #available(iOS 26, *) {
      // In the bar's own glass: a glass of its own, with the bar's hidden, is carried on iOS 26
      // into the button in the same corner of the next page, as a square. The bar's glass would
      // stay over the pane, so it goes while the pane is drawn, its copy standing in for it.
      ToolbarItem(placement: .topBarTrailing) {
        button
          // The bar's own style holds its pressed label over the pane's copy as the pane opens.
          .buttonStyle(.plain)
          .growsConnectLinkPane(
            morph, glass: CGSize(width: MapRoundButtonStyle.side, height: MapRoundButtonStyle.side))
      }
      .sharedBackgroundVisibility(morph.isPresented ? .hidden : .automatic)
    } else {
      ToolbarItem(placement: .topBarTrailing) {
        button
          .buttonStyle(MapRoundButtonStyle())
          .growsConnectLinkPane(morph)
      }
    }
  }

  private var button: some View {
    Button(action: morph.open) {
      ConnectQRIcon()
        .frame(width: Self.iconSide, height: Self.iconSide)
        .frame(
          width: MapRoundButtonStyle.barGlassLabel.width,
          height: MapRoundButtonStyle.barGlassLabel.height)
    }
    .accessibilityLabel(ConnectLinkModel.showButton)
  }

  /// The system's `qrcode` symbol's size in the bar.
  static let iconSide = 20.0
}
