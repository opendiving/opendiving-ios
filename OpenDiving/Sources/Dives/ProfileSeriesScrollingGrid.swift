import OpenDivingKit
import SwiftUI

/// The series grid with its header held still and the rows scrolling under it, at its own height
/// up to what it is offered. Each part is a copy of the whole grid showing only that part, so the
/// header's columns stay the rows' columns, which two separate grids would not.
struct ProfileSeriesScrollingGrid: View {
  let chart: ProfileChart
  @Binding var shown: Set<ProfileSeries>
  let content: ProfileSeriesGrid.Content
  var style = ProfileSeriesGrid.Style.full
  var padding = EdgeInsets()
  /// At the grid's own width rather than the width offered.
  var hugsWidth = false
  /// Told how wide the grid's column of labels is.
  var onLabelsLaidOut: ((CGFloat) -> Void)?

  /// Where the header ends, padding and rule included.
  @State private var headerHeight = 0.0
  @State private var gridHeight = CGFloat.infinity

  var body: some View {
    VStack(spacing: 0) {
      grid(.header)
        .fixedSize(horizontal: hugsWidth, vertical: true)
        .frame(height: headerHeight, alignment: .top)
      ScrollView {
        grid(.rows)
          .fixedSize(horizontal: hugsWidth, vertical: false)
          .onGeometryChange(for: CGFloat.self, of: \.size.height) { gridHeight = $0 }
          // The header's copy in this one sits above the scroll view's top, out of sight.
          .padding(.top, -headerHeight)
      }
      .scrollBounceBehavior(.basedOnSize)
      .frame(maxHeight: max(0, gridHeight - headerHeight))
    }
  }

  private func grid(_ part: ProfileSeriesGrid.Part) -> some View {
    ProfileSeriesGrid(
      chart: chart, shown: $shown, content: content, style: style, part: part,
      onHeaderLaidOut: part == .header ? { headerHeight = padding.top + $0 } : nil,
      onLabelsLaidOut: part == .header ? onLabelsLaidOut : nil
    )
    .padding(padding)
  }
}

#Preview {
  @Previewable @State var shown = ProfileChart.preview.defaultSeries
  ProfileSeriesScrollingGrid(
    chart: .preview, shown: $shown, content: .readings(at: 1_800_000, eventReach: 30_000),
    padding: EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)
  )
  .frame(height: 240)
}
