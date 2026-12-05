import OpenDivingKit
import SwiftUI

/// The full-screen chart's readout, beside the plot: the readings at the crosshair in a narrow
/// column per computer under its initials. A tap or a slide to the right opens it over the plot,
/// naming each computer and series in full; a tap or a slide back closes it.
struct ProfileReadoutPane: View {
  let table: ProfileReadoutTable
  let elapsed: String?
  let event: ProfileChartEvent?
  let eventText: String?

  @State private var isExpanded = false

  var body: some View {
    pane(.compact)
      // Rigid at its own width, so the stack hands the plot everything else.
      .fixedSize(horizontal: true, vertical: false)
      .opacity(isExpanded ? 0 : 1)
      .overlay(alignment: .topLeading) {
        if isExpanded {
          pane(.expanded)
            .fixedSize()
            .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .topLeading)))
        }
      }
      .animation(.snappy(duration: 0.25), value: isExpanded)
  }

  private func pane(_ style: ProfileReadoutTableView.Style) -> some View {
    ProfileReadoutTableView(
      table: table, elapsed: elapsed, event: event, eventText: eventText, style: style
    )
    .padding(10)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    .contentShape(RoundedRectangle(cornerRadius: 12))
    .onTapGesture { isExpanded.toggle() }
    .gesture(
      DragGesture(minimumDistance: 12).onEnded { drag in
        if drag.translation.width > Self.slide {
          isExpanded = true
        } else if drag.translation.width < -Self.slide {
          isExpanded = false
        }
      }
    )
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityHint(isExpanded ? "Narrows the readout" : "Names each computer and series")
  }

  /// How far a finger slides the pane open or closed.
  private static let slide = 24.0
}

#Preview {
  let chart = ProfileChart.preview
  let layout = chart.layout(showing: chart.defaultSeries)
  HStack(alignment: .top) {
    ProfileReadoutPane(
      table: layout.readoutTable(at: 600_000),
      elapsed: DiveProfileMath.formatElapsed(milliseconds: 600_000), event: nil, eventText: nil)
    Spacer()
  }
  .padding()
}
