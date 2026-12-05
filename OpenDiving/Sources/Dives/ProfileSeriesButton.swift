import OpenDivingKit
import SwiftUI

/// The legend and the control for what is plotted: a button sliding up the series grid across
/// the screen's width.
struct ProfileSeriesButton: View {
  let chart: ProfileChart
  @Binding var shown: Set<ProfileSeries>

  @State private var isPresented = false

  var body: some View {
    Button {
      isPresented = true
    } label: {
      Image(.slidersHorizontal)
        .frame(minWidth: 44, minHeight: 44)
    }
    .accentRow()
    .accessibilityLabel("Series")
    .sheet(isPresented: $isPresented) {
      ScrollView {
        ProfileSeriesGrid(chart: chart, shown: $shown, content: .swatches)
          .padding(.horizontal)
          .padding(.top, 24)
          .padding(.bottom)
      }
      .presentationDetents([.medium, .large])
      .presentationDragIndicator(.visible)
      // The page stays live above the pane, so each switch shows on the plot as it is made.
      .presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }
  }
}

#Preview {
  @Previewable @State var shown = ProfileChart.preview.defaultSeries
  ProfileSeriesButton(chart: .preview, shown: $shown)
}
