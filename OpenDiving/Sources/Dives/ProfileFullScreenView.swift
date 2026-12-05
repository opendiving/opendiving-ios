import OpenDivingKit
import SwiftUI

/// The profile chart across the whole screen, with the same selection as the dive page's chart.
/// It opens on its side, whichever way the phone is held, and turns with the phone from the first
/// time the phone is turned: upright, the series grid reads the plot under it.
struct ProfileFullScreenView: View {
  let chart: ProfileChart
  @Binding var shown: Set<ProfileSeries>

  /// How the phone was held as the screen opened, which a turn is told from.
  @State private var heldAtOpen = UIDevice.current.orientation

  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ProfileChartPlot(chart: chart, shown: $shown, mode: .fullScreen(close: close))
      .padding(8)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color.pageBackground)
      .onAppear {
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        OrientationLock.set(.landscape)
      }
      .onDisappear {
        UIDevice.current.endGeneratingDeviceOrientationNotifications()
        OrientationLock.set(.portrait)
      }
      .onReceive(
        NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)
      ) { _ in
        followTheTurn()
      }
  }

  private func followTheTurn() {
    let now = UIDevice.current.orientation
    // Unknown until the phone first reports, which is not a turn.
    guard heldAtOpen != .unknown else {
      heldAtOpen = now
      return
    }
    guard now != heldAtOpen, now == .portrait || now.isLandscape else { return }
    OrientationLock.allow(.allButUpsideDown)
  }

  /// Back to portrait first, so the cover folds away the way it came.
  private func close() {
    OrientationLock.set(.portrait)
    dismiss()
  }
}

#Preview {
  @Previewable @State var shown = ProfileChart.preview.defaultSeries
  ProfileFullScreenView(chart: .preview, shown: $shown)
}
