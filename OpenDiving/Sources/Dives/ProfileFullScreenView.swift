import OpenDivingKit
import SwiftUI

/// The profile chart across the whole screen, with the same selection as the dive page's chart.
/// It opens the way the phone is held and turns with it: on its side, the series grid in a pane
/// beside the plot; upright, under it.
struct ProfileFullScreenView: View {
  let chart: ProfileChart
  @Binding var shown: Set<ProfileSeries>

  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ProfileChartPlot(chart: chart, shown: $shown, mode: .fullScreen(close: close))
      .padding(8)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color.pageBackground)
      // Allowing landscape turns the screen at once where the phone is already on its side.
      .onAppear { OrientationLock.allow(.allButUpsideDown) }
      .onDisappear { OrientationLock.set(.portrait) }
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
