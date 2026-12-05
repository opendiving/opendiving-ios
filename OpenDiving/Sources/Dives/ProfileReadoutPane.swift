import OpenDivingKit
import SwiftUI

/// The full-screen chart's series grid on its side: a column the screen's height beside the
/// plot, the grid with its labels out of sight past the edge and its cells small enough for
/// every series. A slide to the right pulls it open over the plot under the finger, the labels
/// coming in and the cells growing to full size; a slide back, its handle or a tap on the plot
/// closes it.
struct ProfileReadoutPane: View {
  let chart: ProfileChart
  @Binding var shown: Set<ProfileSeries>
  @Binding var isOpen: Bool
  let at: Double?
  let eventReach: Double

  /// How open a slide in progress holds the pane, nil between slides.
  @State private var sliding: Double?
  /// Whether the slide in progress runs across, decided on its first move, rather than up or
  /// down the rows.
  @State private var slidesAcross: Bool?
  @State private var labelsWidth = 0.0

  var body: some View {
    let openness = sliding ?? (isOpen ? 1 : 0)
    // The pane holds its narrowest width in the row, so the plot keeps its size as it opens.
    Color.clear
      .frame(width: width(openness: 0))
      .frame(maxHeight: .infinity)
      .overlay(alignment: .topLeading) {
        Panel(
          chart: chart, shown: $shown, at: at, eventReach: eventReach, openness: openness,
          labelsWidth: labelsWidth, width: width,
          onLabelsLaidOut: { labelsWidth = $0 },
          toggle: { withAnimation(Self.settle) { isOpen.toggle() } }
        )
        .gesture(slide)
        // Unmeasured, the labels would show past the column for a frame.
        .opacity(labelsWidth > 0 ? 1 : 0)
      }
  }

  private var slide: some Gesture {
    DragGesture(minimumDistance: 10)
      .onChanged { drag in
        let across = slidesAcross ?? (abs(drag.translation.width) > abs(drag.translation.height))
        slidesAcross = across
        guard across else { return }
        sliding = openness(after: drag.translation.width)
      }
      .onEnded { drag in
        defer { slidesAcross = nil }
        guard slidesAcross == true else { return }
        let landing = openness(after: drag.predictedEndTranslation.width)
        withAnimation(Self.settle) {
          isOpen = landing > 0.5
          sliding = nil
        }
      }
  }

  /// How open the pane is with its edge `translation` points from where the slide began, the
  /// edge keeping under the finger.
  private func openness(after translation: Double) -> Double {
    let span = width(openness: 1) - width(openness: 0)
    let start = isOpen ? 1.0 : 0
    return min(1, max(0, start + translation / max(span, 1)))
  }

  /// The pane's width at `openness`: the columns at their width then, and as much of the labels
  /// and the padding before them as it shows.
  private func width(openness: Double) -> Double {
    let count = Double(chart.computers.count)
    let columns =
      count * ProfileSeriesGrid.cellWidth(openness: openness) + count
      * ProfileSeriesGrid.columnSpacing
    return columns + Self.padding.trailing + Self.handleWidth
      + openness * (Self.padding.leading + labelsWidth)
  }

  private static let padding = EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10)
  private static let handleWidth = 20.0
  private static let settle = Animation.snappy(duration: 0.25)

  /// The pane at one openness, which an animation between two steps through, the cells' sizes
  /// and type with it.
  private struct Panel: View, Animatable {
    let chart: ProfileChart
    @Binding var shown: Set<ProfileSeries>
    let at: Double?
    let eventReach: Double
    var openness: Double
    let labelsWidth: Double
    let width: (Double) -> Double
    let onLabelsLaidOut: (CGFloat) -> Void
    let toggle: () -> Void

    var animatableData: Double {
      get { openness }
      set { openness = newValue }
    }

    var body: some View {
      HStack(alignment: .top, spacing: 0) {
        ProfileSeriesScrollingGrid(
          chart: chart, shown: $shown, content: .readings(at: at, eventReach: eventReach),
          style: .pane(openness: openness), padding: ProfileReadoutPane.padding,
          // At its own width, which the scroll view does not hand on to it.
          hugsWidth: true, onLabelsLaidOut: onLabelsLaidOut
        )
        // Held by its trailing edge, so what the pane is too narrow for is the labels.
        .frame(width: width(openness) - ProfileReadoutPane.handleWidth, alignment: .trailing)
        .clipped()
        handle
      }
      .frame(maxHeight: .infinity, alignment: .top)
      .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    /// The edge the pane opens and closes by, which says which way it goes.
    private var handle: some View {
      Image(systemName: openness > 0.5 ? "chevron.left" : "chevron.right")
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(width: ProfileReadoutPane.handleWidth)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .accessibilityLabel(openness > 0.5 ? "Close the series labels" : "Show the series labels")
        .accessibilityAddTraits(.isButton)
    }
  }
}

#Preview {
  @Previewable @State var shown = ProfileChart.preview.defaultSeries
  @Previewable @State var isOpen = false
  HStack(alignment: .top) {
    ProfileReadoutPane(
      chart: .preview, shown: $shown, isOpen: $isOpen, at: 600_000, eventReach: 30_000)
    Spacer()
  }
  .padding()
}
