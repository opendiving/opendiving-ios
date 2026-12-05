import OpenDivingKit
import SwiftUI

/// The full-screen chart's series grid on its side: a pane the screen's height at its leading
/// edge, as a sheet is at its bottom, the grid's labels out of sight past the pane's edge and its
/// cells small enough for every series. A slide to the right pulls it open over the plot under
/// the finger, the labels coming in and the cells growing to full size; a slide back, a tap on
/// its pull tag or on the plot closes it.
struct ProfileReadoutPane: View {
  let chart: ProfileChart
  @Binding var shown: Set<ProfileSeries>
  @Binding var isOpen: Bool
  let at: Double?
  let eventReach: Double

  /// How open a slide in progress holds the pane, nil between slides.
  @State private var sliding: Double?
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
          toggle: { withAnimation(Self.snap) { isOpen.toggle() } }
        )
        .gesture(
          AcrossPan(
            onChanged: { sliding = self.openness(after: $0) },
            onEnded: settle
          )
        )
        // Unmeasured, the labels would show past the column for a frame.
        .opacity(labelsWidth > 0 ? 1 : 0)
      }
  }

  /// Opens or closes the pane where a slide lets go, carried on by the speed it let go at.
  private func settle(translation: Double, velocity: Double) {
    let landing = openness(after: translation + velocity * Self.flickReach)
    withAnimation(Self.snap) {
      isOpen = landing > 0.5
      sliding = nil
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
    return columns + Self.padding.trailing + Self.tagWidth
      + openness * (Self.padding.leading + labelsWidth)
  }

  private static let padding = EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10)
  private static let tagWidth = 20.0
  private static let snap = Animation.snappy(duration: 0.25)
  /// How many seconds of the speed a slide lets go at count toward where it lands.
  private static let flickReach = 0.2

  /// The corners of a sheet, which each system draws its own and neither names: measured, 35
  /// from iOS 26 and 10 before.
  private static var sheetCorner: Double {
    if #available(iOS 26, *) { 35 } else { 10 }
  }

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
      HStack(spacing: 0) {
        ProfileSeriesScrollingGrid(
          chart: chart, shown: $shown, content: .readings(at: at, eventReach: eventReach),
          style: .pane(openness: openness), padding: ProfileReadoutPane.padding,
          // At its own width, which the scroll view does not hand on to it.
          hugsWidth: true, onLabelsLaidOut: onLabelsLaidOut
        )
        // Held by its trailing edge, so what the pane is too narrow for is the labels.
        .frame(width: width(openness) - ProfileReadoutPane.tagWidth, alignment: .trailing)
        .frame(maxHeight: .infinity, alignment: .top)
        .clipped()
        pullTag
      }
      .background {
        UnevenRoundedRectangle(
          bottomTrailingRadius: ProfileReadoutPane.sheetCorner,
          topTrailingRadius: ProfileReadoutPane.sheetCorner
        )
        .fill(.regularMaterial)
        // Past the safe area to the screen's edges, the grid inside it staying clear of the
        // island and the home indicator.
        .ignoresSafeArea(edges: [.vertical, .leading])
      }
    }

    /// The pane's grabber, on the edge it is pulled by.
    private var pullTag: some View {
      Capsule()
        .fill(.tertiary)
        .frame(width: 5, height: 36)
        .frame(width: ProfileReadoutPane.tagWidth)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .accessibilityElement()
        .accessibilityLabel(openness > 0.5 ? "Hide the series labels" : "Show the series labels")
        .accessibilityAddTraits(.isButton)
    }
  }

  /// A pan that starts only across, so a slide up or down the grid scrolls its rows and one
  /// across moves the pane rather than pressing the cell it started on. UIKit's, because SwiftUI's
  /// drag never begins over the grid's buttons.
  private struct AcrossPan: UIGestureRecognizerRepresentable {
    /// The finger's distance across from where the slide began.
    let onChanged: (Double) -> Void
    /// The distance across and the speed across, in points a second, as the finger lifts.
    let onEnded: (Double, Double) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
      let pan = UIPanGestureRecognizer()
      pan.delegate = context.coordinator
      return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
      let across = Double(context.converter.localTranslation?.x ?? 0)
      switch pan.state {
      case .began, .changed:
        onChanged(across)
      case .ended:
        onEnded(across, Double(context.converter.localVelocity?.x ?? 0))
      case .cancelled, .failed:
        onEnded(across, 0)
      default:
        break
      }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
      func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
        let velocity = pan.velocity(in: pan.view)
        return abs(velocity.x) > abs(velocity.y)
      }

      // The rows' scroll waits on the slide, which gives way at once to a move up or down.
      func gestureRecognizer(
        _ recognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy other: UIGestureRecognizer
      ) -> Bool {
        other.view is UIScrollView
      }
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
}
