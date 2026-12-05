import OpenDivingKit
import SwiftUI

/// The profile chart across the whole screen, turned on its side: the readout pane at the left,
/// the plot filling the rest, and the same selection as the dive page's chart.
struct ProfileFullScreenView: View {
  let chart: ProfileChart
  @Binding var shown: Set<ProfileSeries>

  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ProfileChartPlot(chart: chart, shown: $shown, mode: .fullScreen(close: close))
      .padding(8)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color.pageBackground)
      .onAppear { OrientationLock.set(.landscape) }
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
