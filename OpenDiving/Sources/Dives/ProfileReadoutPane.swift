import OpenDivingKit
import SwiftUI

/// The full-screen chart's readings on its side: a column the screen's height beside the plot,
/// the series grid's values under each computer's initials. A tap or a slide to the right opens
/// the whole grid over the plot, each computer and series named and each cell a switch; a slide
/// back or its handle closes it.
struct ProfileReadoutPane: View {
  let chart: ProfileChart
  @Binding var shown: Set<ProfileSeries>
  let at: Double?
  let eventReach: Double

  @State private var isExpanded = false

  var body: some View {
    panel(.compact)
      // Rigid at its own width, so the stack hands the plot everything else.
      .fixedSize(horizontal: true, vertical: false)
      .contentShape(RoundedRectangle(cornerRadius: 12))
      .onTapGesture { isExpanded = true }
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isButton)
      .accessibilityHint("Opens the series grid")
      .accessibilityAction { isExpanded = true }
      .opacity(isExpanded ? 0 : 1)
      .overlay(alignment: .topLeading) {
        if isExpanded {
          panel(.full)
            .fixedSize(horizontal: true, vertical: false)
            .transition(.move(edge: .leading).combined(with: .opacity))
        }
      }
      .animation(.snappy(duration: 0.25), value: isExpanded)
  }

  private func panel(_ style: ProfileSeriesGrid.Style) -> some View {
    HStack(spacing: 0) {
      ScrollView {
        ProfileSeriesGrid(
          chart: chart, shown: $shown, content: .readings(at: at, eventReach: eventReach),
          style: style
        )
        .padding(10)
        // At its own width, which the scroll view does not hand on to it.
        .fixedSize(horizontal: true, vertical: false)
      }
      .scrollBounceBehavior(.basedOnSize)
      handle
    }
    .frame(maxHeight: .infinity, alignment: .top)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    .gesture(
      DragGesture(minimumDistance: 12).onEnded { drag in
        if drag.translation.width > Self.slide {
          isExpanded = true
        } else if drag.translation.width < -Self.slide {
          isExpanded = false
        }
      }
    )
  }

  /// The edge the pane opens and closes by, which says which way it goes.
  private var handle: some View {
    Image(systemName: isExpanded ? "chevron.left" : "chevron.right")
      .font(.caption)
      .foregroundStyle(.secondary)
      .frame(width: 20)
      .frame(maxHeight: .infinity)
      .contentShape(Rectangle())
      .onTapGesture { isExpanded.toggle() }
      .accessibilityLabel(isExpanded ? "Close the series grid" : "Open the series grid")
      .accessibilityAddTraits(.isButton)
  }

  /// How far a finger slides the pane open or closed.
  private static let slide = 24.0
}

#Preview {
  @Previewable @State var shown = ProfileChart.preview.defaultSeries
  HStack(alignment: .top) {
    ProfileReadoutPane(chart: .preview, shown: $shown, at: 600_000, eventReach: 30_000)
    Spacer()
  }
  .padding()
}
