import Charts
import OpenDivingKit
import SwiftUI

/// The chart itself: the depth plot with its two edges, the rows under it on
/// one time axis, the markers on the depth plot's baseline, and a drag scrubber. Every
/// number on it is a Kit string drawn verbatim — never Swift Charts' own axis labels, which
/// format in the phone's region.
struct ProfileChartPlot: View {
  enum Mode {
    /// On the dive page: a fixed height, the readout over the plot, the series grid behind a
    /// button, and a way into full screen.
    case card(openFullScreen: () -> Void)
    /// Filling the screen: the series grid reading the plot — under it upright, in a pane beside
    /// it on its side — and holding its instant once the finger lifts, since it is read with the
    /// finger off the glass.
    case fullScreen(close: () -> Void)
  }

  let chart: ProfileChart
  @Binding var shown: Set<ProfileSeries>
  let mode: Mode

  /// The card's instant under the finger, while it is down.
  @State private var selected: Double?
  /// The full screen's crosshair, which stays where a tap or a drag leaves it.
  @State private var held: Double?
  /// The finger on the full screen's plot.
  @State private var touch: Touch?
  @State private var plotFrame = CGRect.zero
  /// The stretch on screen, nil until a first zoom. The card's load between recordings takes
  /// this view away, so a new recording starts whole.
  @State private var zoom: ProfileTimeWindow?
  /// Two fingers on the plot: the window they landed on, and how far across it.
  @State private var fingers: (window: ProfileTimeWindow, from: Double)?
  /// A zoom button's step or hold, under way.
  @State private var zooming: Task<Void, Never>?
  /// The full screen's grid pulled open over the plot, on its side.
  @State private var isPaneOpen = false

  @Environment(\.verticalSizeClass) private var verticalSizeClass
  /// How tall an axis number is, to tell which of them fit the plot's height.
  @ScaledMetric(relativeTo: .caption2) private var axisLabelHeight = 13.0

  var body: some View {
    let layout = chart.layout(showing: shown)
    let markersShown = !layout.events.isEmpty
    let bands = Bands(panelCount: layout.placement.panels.count)
    // Two fingers move the plot and take the crosshair off it, though the first to land has
    // already started the readout.
    let at = fingers == nil ? (isFullScreen ? held : selected).map(onScreen) : nil
    let event = at.flatMap { markersShown ? layout.event(near: $0, within: eventReach) : nil }
    let plot = plot(layout: layout, bands: bands, markersShown: markersShown, at: at)
      .overlay {
        if layout.shown.isEmpty && !markersShown {
          Text("Every series is hidden. Pick one in the series grid to plot it.")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .allowsHitTesting(false)
        }
      }

    switch mode {
    case .card:
      VStack(alignment: .trailing, spacing: 4) {
        controls
        plot
          .frame(height: bands.total + 28)
          .overlay(
            alignment: at.map { $0 < Double(window.start + window.end) / 2 } ?? true
              ? .topTrailing : .topLeading
          ) {
            if let at {
              ProfileReadoutTableView(
                table: layout.readoutTable(at: at),
                elapsed: DiveProfileMath.formatElapsed(milliseconds: at), event: event,
                eventText: event.map(layout.markerText)
              )
              .padding(8)
              .frame(maxWidth: 320, alignment: .leading)
              .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
              .padding(.horizontal, 44)
              .allowsHitTesting(false)
            }
          }
      }
    case .fullScreen:
      Group {
        if verticalSizeClass == .compact {
          HStack(alignment: .top, spacing: 8) {
            // At the screen's edge, unpadded, so the pane runs to it.
            ProfileReadoutPane(
              chart: chart, shown: $shown, isOpen: $isPaneOpen, at: at, eventReach: eventReach
            )
            // Over the plot once it opens.
            .zIndex(1)
            VStack(alignment: .trailing, spacing: Self.underControls) {
              controls
              plot.frame(maxHeight: .infinity)
            }
            .padding([.vertical, .trailing], 8)
            .simultaneousGesture(
              TapGesture().onEnded {
                withAnimation(.snappy(duration: 0.25)) { isPaneOpen = false }
              },
              isEnabled: isPaneOpen)
          }
        } else {
          VStack(alignment: .trailing, spacing: 0) {
            controls
              .padding(.bottom, Self.underControls)
            plot.frame(maxHeight: .infinity)
            Divider()
            // The stack offers its less flexible child half first, so the grid takes its own
            // height up to half the screen and the plot the rest.
            ProfileSeriesScrollingGrid(
              chart: chart, shown: $shown, content: .readings(at: at, eventReach: eventReach),
              padding: EdgeInsets(top: 12, leading: 0, bottom: 12, trailing: 0)
            )
          }
          .padding(8)
        }
      }
      .onDisappear(perform: stopZooming)
    }
  }

  /// Clear of the round exit button for a right-hand label drawn above the plot's top.
  private static let underControls = 14.0

  private var isFullScreen: Bool {
    if case .fullScreen = mode { true } else { false }
  }

  @ViewBuilder private var controls: some View {
    switch mode {
    case .card(let openFullScreen):
      HStack(spacing: 0) {
        if isZoomed {
          Button {
            zoom = nil
          } label: {
            Image(.zoomOut)
              .frame(minWidth: 44, minHeight: 44)
          }
          .accentRow()
          .accessibilityLabel("Zoom out")
        }
        ProfileSeriesButton(chart: chart, shown: $shown)
        Button(action: openFullScreen) {
          Image(.maximize)
            .frame(minWidth: 44, minHeight: 44)
        }
        .accentRow()
        .accessibilityLabel("Full screen")
      }
    case .fullScreen(let close):
      HStack(spacing: 8) {
        ProfileZoomButton(
          isIn: false, zoom: { magnify(zoomIn: false, holding: $0) }, stop: stopZooming
        )
        .disabled(!isZoomed)
        ProfileZoomButton(
          isIn: true, zoom: { magnify(zoomIn: true, holding: $0) }, stop: stopZooming
        )
        .disabled(!window.canZoomIn(duration: chart.duration))
        Button(action: close) {
          Image(systemName: "xmark")
            .frame(
              width: MapRoundButtonStyle.glassLabelSide, height: MapRoundButtonStyle.glassLabelSide)
        }
        .mapRoundButton()
        .accessibilityLabel("Exit full screen")
      }
    }
  }

  // MARK: The plot

  private func plot(layout: ProfileChartLayout, bands: Bands, markersShown: Bool, at: Double?)
    -> some View
  {
    let ticks = chart.timeTicks(plotWidth: plotWidth, window: window)
    let left = layout.leftLabels.map { label in
      AxisLabel(y: bands.y(label.position, panel: nil), text: label.text, under: nil)
    }
    let rows = layout.panelRows.flatMap { row in
      [
        AxisLabel(y: bands.top(row.index), text: row.top, under: nil),
        AxisLabel(y: bands.top(row.index) - Bands.panelHeight, text: row.bottom, under: nil),
      ]
    }
    let right = layout.rightLabels.map { label in
      AxisLabel(y: bands.y(label.position, panel: nil), text: label.text, under: label.under)
    }
    let fit = fitted(left: left, rows: rows, right: right, bands: bands)
    let leftColor = layout.placement.left?.color ?? .secondary
    let rightColor = layout.placement.right?.color ?? .secondary
    let underColor = layout.placement.underRight?.color ?? .secondary
    let dots = (at.map(layout.readouts(at:)) ?? []).compactMap { readout -> Dot? in
      guard let sample = readout.sample, !sample.offScale,
        (window.start...window.end).contains(sample.time)
      else { return nil }
      return Dot(
        id: readout.id, time: Double(sample.time),
        y: bands.y(sample.offset, panel: readout.panelIndex),
        color: readout.channel.color)
    }

    let domain = Double(window.start)...Double(max(window.end, 1))
    let curves = layout.shown.filter { !isFilledDepth($0, layout) }.map { plotted in
      Curve(
        id: plotted.id, points: points(plotted, bands), color: plotted.line.channel.color,
        dash: plotted.line.channel.dash(position: chart.computers[plotted.line.computer].position)
          .map { CGFloat($0) })
    }

    let marks = Chart {
      ForEach(fills(layout, bands)) { fill in
        AreaPlot(
          fill.points, x: .value("Time", \.time), yStart: .value("Surface", \.surface),
          yEnd: .value("Value", \.y), series: .value("Run", \.run)
        )
        .foregroundStyle(fill.color)
      }

      ForEach(curves) { curve in
        LinePlot(
          curve.points, x: .value("Time", \.time), y: .value("Value", \.y),
          series: .value("Run", \.run)
        )
        .foregroundStyle(curve.color)
        .lineStyle(
          StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round, dash: curve.dash))
      }

      if markersShown {
        ForEach(Array(layout.events.enumerated()), id: \.offset) { _, event in
          RuleMark(
            x: .value("Time", Double(event.time)), yStart: .value("Baseline", bands.plotBottom),
            yEnd: .value("Tick", bands.plotBottom + Bands.eventTick)
          )
          .foregroundStyle(event.color)
          .lineStyle(StrokeStyle(lineWidth: 1))
          PointMark(
            x: .value("Time", Double(event.time)),
            y: .value("Glyph", bands.plotBottom + Bands.eventTick + Bands.eventGlyph)
          )
          .symbol(event.symbol)
          .symbolSize(40)
          .foregroundStyle(event.color)
        }
      }

      if let at {
        RuleMark(
          x: .value("Time", at), yStart: .value("Foot", 0.0), yEnd: .value("Top", bands.total)
        )
        .foregroundStyle(Color(.secondaryLabel))
        .lineStyle(StrokeStyle(lineWidth: 1))
        ForEach(dots) { dot in
          PointMark(x: .value("Time", dot.time), y: .value("Value", dot.y))
            .symbolSize(50)
            .foregroundStyle(dot.color)
        }
      }
    }
    .chartXScale(domain: domain)
    .chartYScale(domain: 0...bands.total)
    .chartXAxis {
      AxisMarks(values: ticks.map(\.position)) { value in
        // A notch over each label, solid, rather than the default's dashed rule through it.
        AxisTick(length: 4, stroke: StrokeStyle(lineWidth: 1))
        AxisValueLabel(anchor: .top, collisionResolution: .disabled) {
          Text(ticks[value.index].text)
        }
      }
    }
    .chartYAxis {
      AxisMarks(position: .leading, values: fit.left.map(\.y)) { value in
        AxisGridLine()
        AxisValueLabel(collisionResolution: .disabled) {
          Text(fit.left[value.index].text).foregroundStyle(leftColor)
        }
      }
      AxisMarks(position: .leading, values: rows.map(\.y)) { value in
        AxisGridLine()
        AxisValueLabel(collisionResolution: .disabled) {
          Text(fit.rows[value.index] ? rows[value.index].text : "")
            .font(.caption2).foregroundStyle(.secondary)
        }
      }
      AxisMarks(position: .trailing, values: fit.right.map(\.y)) { value in
        AxisValueLabel(collisionResolution: .disabled) {
          VStack(alignment: .leading, spacing: 0) {
            Text(fit.right[value.index].text).foregroundStyle(rightColor)
            if let under = fit.right[value.index].under {
              Text(under).foregroundStyle(underColor)
            }
          }
        }
      }
    }

    return zoomable(touchable(marks))
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(layout.summary())
  }

  /// The numbers that fit the chart's height without one overlapping another. On the leading
  /// edge each row's top number goes first, then the depth plot's from the top, which thin to
  /// every second or third with their gridlines, then each row's bottom number; a row keeps
  /// both its rules. On the trailing edge the numbers go from the top, two lines tall where
  /// another scale's is under one.
  private func fitted(left: [AxisLabel], rows: [AxisLabel], right: [AxisLabel], bands: Bands)
    -> (left: [AxisLabel], rows: [Bool], right: [AxisLabel])
  {
    guard plotFrame.height > 0 else { return (left, rows.map { _ in true }, right) }
    let scale = plotFrame.height / bands.total
    func extent(_ label: AxisLabel) -> ClosedRange<Double> {
      let middle = (bands.total - label.y) * scale
      let half = axisLabelHeight * (label.under == nil ? 1 : 2) / 2
      return (middle - half)...(middle + half)
    }
    // Each row's two numbers, its top then its bottom.
    let tops = stride(from: 0, to: rows.count, by: 2).map { rows[$0] }
    let bottoms = stride(from: 1, to: rows.count, by: 2).map { rows[$0] }
    let edge = left.sorted { $0.y > $1.y }
    let leading = AxisLabelFit.drawn((tops + edge + bottoms).map(extent), gap: Self.labelGap)
    let rowsDrawn = rows.indices.map { index in
      index.isMultiple(of: 2) ? leading[index / 2] : leading[tops.count + edge.count + index / 2]
    }
    let trailing = right.sorted { $0.y > $1.y }
    let trailingDrawn = AxisLabelFit.drawn(trailing.map(extent), gap: Self.labelGap)
    return (
      zip(edge, leading[tops.count..<(tops.count + edge.count)]).filter(\.1).map(\.0),
      rowsDrawn,
      zip(trailing, trailingDrawn).filter(\.1).map(\.0)
    )
  }

  private static let labelGap = 2.0

  /// The chart's zoom, on its own because in the chain above it takes the expression past what
  /// the type-checker in the oldest Xcode CI builds with will finish.
  private func zoomable(_ chart: some View) -> some View {
    chart
      // Zoomed, the curves run on past both ends of the plot. Whole, nothing does, and a dot at
      // the plot's edge keeps its outer half. An inset rather than a condition, so the plot
      // keeps its identity as a pinch leaves the whole dive.
      .chartPlotStyle { $0.clipShape(Rectangle().inset(by: isZoomed ? 0 : -8)) }
      .chartBackground { proxy in
        GeometryReader { geometry in
          let frame = proxy.plotFrame.map { geometry[$0] } ?? .zero
          Color.clear.onChange(of: frame, initial: true) { plotFrame = frame }
        }
      }
      .gesture(twoFingers(.pinch))
      .gesture(twoFingers(.slide, isEnabled: isZoomed))
  }

  /// The depth line the water column is filled under, which is drawn as its edge; any other
  /// computer's depth is a line in its own pattern.
  private func isFilledDepth(_ plotted: ProfilePlottedLine, _ layout: ProfileChartLayout) -> Bool {
    plotted.line.channel == .depth && plotted.id == layout.plotted(.depth)?.id
  }

  /// The water column under the first depth curve shown and the band above the first ceiling,
  /// each filled from the surface per run, so neither spans a stretch nothing was recorded in.
  private func fills(_ layout: ProfileChartLayout, _ bands: Bands) -> [Fill] {
    [(ProfileChannel.depth, 0.15), (.ceiling, 0.25)].compactMap { channel, opacity in
      layout.plotted(channel).map { plotted in
        Fill(
          id: channel.rawValue, points: points(plotted, bands),
          color: channel.color.opacity(opacity))
      }
    }
  }

  private func points(_ plotted: ProfilePlottedLine, _ bands: Bands) -> [PlotPoint] {
    let surface = bands.top(plotted.panelIndex)
    // Series names are global to a chart, so each run is named after its line as well:
    // a bare run index would join one channel's run to another's and draw both in one style.
    return plotted.paths(in: window, plotWidth: plotWidth).enumerated().flatMap { run, path in
      path.map {
        PlotPoint(
          time: $0.time, y: bands.y($0.offset, panel: plotted.panelIndex), surface: surface,
          run: "\(plotted.id) \(run)")
      }
    }
  }

  private var plotWidth: Double { max(plotFrame.width, 1) }

  /// How near the finger a marker is named: 8 points, in the axis's milliseconds.
  private var eventReach: Double { Double(window.span) / plotWidth * 8 }

  // MARK: Zoom

  private var window: ProfileTimeWindow { zoom ?? ProfileTimeWindow(duration: chart.duration) }

  private var isZoomed: Bool { window.isZoomed(duration: chart.duration) }

  /// How far across the plot `x` is, in the chart's own points: 0 at its leading edge, 1 at its
  /// trailing one, and past either beyond it.
  private func across(_ x: Double) -> Double {
    (x - plotFrame.minX) / plotWidth
  }

  /// ``across(_:)``, held to the plot.
  private func fraction(_ x: Double) -> Double {
    min(1, max(0, across(x)))
  }

  /// The instant at `x`, held to the window.
  private func instant(at x: Double) -> Double {
    window.instant(at: fraction(x))
  }

  private func onScreen(_ instant: Double) -> Double {
    min(Double(window.end), max(Double(window.start), instant))
  }

  /// One finger: on the card it reads the plot while it is down; in full screen it moves the
  /// crosshair, which stays, or a zoomed plot.
  @ViewBuilder private func touchable(_ chart: some View) -> some View {
    if isFullScreen {
      chart.gesture(oneFinger)
    } else {
      chart.chartXSelection(value: $selected)
    }
  }

  /// A tap puts the crosshair down, a drag that lands on it carries it, and any other drag moves
  /// a zoomed plot or reads a whole one.
  private var oneFinger: some Gesture {
    DragGesture(minimumDistance: 0)
      .onChanged { value in
        // A new landing place is a new finger, should the last one's end have gone unreported.
        if touch?.landing != value.startLocation {
          touch = Touch(landing: value.startLocation, kind: landing(at: value.startLocation.x))
        }
        switch touch?.kind {
        case .crosshair(let offset, _):
          held = onScreen(instant(at: value.location.x) + offset)
        case .still(let start):
          guard hypot(value.translation.width, value.translation.height) > Self.tapSlop
          else { return }
          stopZooming()
          touch?.kind = .pan(start, from: across(value.location.x))
        case .pan(let start, let from):
          zoom = start.scaled(
            by: 1, from: from, to: across(value.location.x), duration: chart.duration)
        case .spent, nil:
          break
        }
      }
      .onEnded { value in
        if case .still = touch?.kind { held = instant(at: value.location.x) }
        touch = nil
      }
  }

  /// What a finger landing at `x` does: carries the crosshair it lands on, without its jumping
  /// to the finger; pans a zoomed plot once it moves, or puts the crosshair down if it lifts
  /// first; and on a whole plot reads it.
  private func landing(at x: Double) -> Touch.Kind {
    if let held, (0...1).contains(window.fraction(of: held)),
      abs(plotFrame.minX + window.fraction(of: held) * plotWidth - x) <= Self.crosshairReach
    {
      return .crosshair(offset: held - instant(at: x), before: held)
    }
    return isZoomed ? .still(window) : .crosshair(offset: 0, before: held)
  }

  /// How far a finger moves before it is a drag rather than a tap.
  private static let tapSlop = 10.0
  /// How near the crosshair a finger lands to take it: half a 44-point target.
  private static let crosshairReach = 22.0

  /// A slide is a pinch that does not spread, so both carry the instant under the fingers.
  private func twoFingers(_ kind: ProfileTwoFingerGesture.Kind, isEnabled: Bool = true)
    -> ProfileTwoFingerGesture
  {
    ProfileTwoFingerGesture(
      kind: kind, isEnabled: isEnabled,
      began: {
        stopZooming()
        fingers = (window, fraction($0))
        // The first finger to land took the crosshair with it; a pinch puts it back.
        if case .crosshair(_, let before) = touch?.kind { held = before }
        touch?.kind = .spent
      },
      changed: { x, scale in
        guard let fingers else { return }
        zoom = fingers.window.scaled(
          by: scale, from: fingers.from, to: fraction(x), duration: chart.duration)
      },
      ended: {
        fingers = nil
        selected = nil
      })
  }

  /// Zooms about the crosshair, or the plot's middle where it is off the plot: one step, eased,
  /// or while `holding`, on at a steady pace until ``stopZooming()`` or the end of the zoom.
  private func magnify(zoomIn: Bool, holding: Bool) {
    zooming?.cancel()
    let start = window
    let anchor = held
    let sign = zoomIn ? 1.0 : -1.0
    zooming = Task {
      let clock = ContinuousClock()
      let began = clock.now
      while !Task.isCancelled {
        let seconds = (clock.now - began) / .seconds(1)
        let progress = min(1, seconds / Self.stepDuration)
        // In doublings of the magnification: one a step, eased out, and one a second held.
        let doublings = holding ? seconds : 1 - pow(1 - progress, 3)
        let next = start.zoomed(
          by: pow(2, sign * doublings), about: anchor, duration: chart.duration)
        zoom = next
        let more =
          zoomIn
          ? next.canZoomIn(duration: chart.duration) : next.isZoomed(duration: chart.duration)
        if !more || (!holding && progress == 1) { return }
        try? await Task.sleep(for: .milliseconds(16))
      }
    }
  }

  private func stopZooming() {
    zooming?.cancel()
    zooming = nil
  }

  private static let stepDuration = 0.3

  // MARK: Geometry

  /// The plot's vertical bands, in chart units with the top at ``total``: the depth plot,
  /// then each row under it with a gap between.
  private struct Bands {
    static let plotHeight = 170.0
    static let panelHeight = 46.0
    static let panelGap = 16.0
    static let eventTick = 9.0
    static let eventGlyph = 6.0

    let panelCount: Int

    var total: Double {
      Self.plotHeight + Double(panelCount) * (Self.panelGap + Self.panelHeight)
    }

    var plotBottom: Double { total - Self.plotHeight }

    func top(_ panel: Int?) -> Double {
      guard let panel else { return total }
      return plotBottom - Self.panelGap - Double(panel) * (Self.panelHeight + Self.panelGap)
    }

    func y(_ offset: Double, panel: Int?) -> Double {
      top(panel) - offset * (panel == nil ? Self.plotHeight : Self.panelHeight)
    }
  }

  private struct PlotPoint {
    let time: Double
    let y: Double
    let surface: Double
    let run: String
  }

  private struct Curve: Identifiable {
    let id: String
    let points: [PlotPoint]
    let color: Color
    let dash: [CGFloat]
  }

  private struct Fill: Identifiable {
    let id: String
    let points: [PlotPoint]
    let color: Color
  }

  private struct Dot: Identifiable {
    let id: String
    let time: Double
    let y: Double
    let color: Color
  }

  private struct AxisLabel {
    let y: Double
    let text: String
    let under: String?
  }

  /// A finger on the full screen's plot, and what it does from where it landed.
  private struct Touch {
    enum Kind {
      /// Carrying the crosshair, `offset` milliseconds from the finger, from where it stood.
      case crosshair(offset: Double, before: Double?)
      /// On a zoomed plot, not yet moved: a tap so far.
      case still(ProfileTimeWindow)
      /// Moving the window it landed on, the instant `from` of the way across under the finger.
      case pan(ProfileTimeWindow, from: Double)
      /// Joined by a second finger, which has the plot until both lift.
      case spent
    }

    let landing: CGPoint
    var kind: Kind
  }
}

extension ProfileChartEvent {
  /// A gas switch in the cylinders' colour; every other marker joins to nothing and is
  /// drawn neutral.
  var color: Color {
    joinsPressure ? ProfileChannel.pressure.color : Color(.secondaryLabel)
  }

  var symbol: BasicChartSymbolShape {
    switch glyph {
    case .diamond: .diamond
    case .triangle: .triangle
    case .circle: .circle
    }
  }

  var systemImage: String {
    switch glyph {
    case .diamond: "diamond.fill"
    case .triangle: "triangle.fill"
    case .circle: "circle.fill"
    }
  }
}

extension ProfileChartPlot {
  /// A forty-minute dive to 18 m with two cylinders, a ceiling, a heart rate and two
  /// markers, for previews.
  static let previewJSON: String = {
    let times = Array(stride(from: 0, through: 2_400_000, by: 20_000))
    let depth = times.map { time -> Int in
      let minutes = Double(time) / 60_000
      return Int(max(0, min(1830, minutes * 600, (40 - minutes) * 300)))
    }
    let temperature = times.map { 2400 - $0 / 20_000 * 2 }
    let pressure = times.map { 2100 - $0 / 20_000 * 10 }
    let ndl = depth.map { $0 > 1500 ? 1200 : 5940 }
    let heartRate = depth.map { 70 + $0 / 60 }
    func series(_ values: [Int], _ times: [Int]) -> String {
      #"{"times":\#(times),"values":\#(values)}"#
    }
    return """
      {"duration":2400000,"depth":\(series(depth, times)),
      "ceiling":\(series([300, 300, 300], [600_000, 620_000, 640_000])),
      "temperature":\(series(temperature, times)),
      "pressures":[{"times":\(times),"values":\(pressure),"gas_number":1}],
      "heart_rate":\(series(heartRate, times)),
      "ndl":\(series(ndl, times)),"tts":null,"ppo2":null,"cns":null,
      "gradient_factor":null,"surface_gradient_factor":null,
      "events":[{"time":4000,"type":"gas_switch","gas_number":1,"label":null},
      {"time":1800000,"type":"safety_stop","gas_number":null,"label":null}],
      "provenance":"file","dive_end_time":2380000}
      """
  }()
}

extension ProfileChart {
  /// ``ProfileChartPlot/previewJSON`` as a Perdix 3's chart, for previews.
  static let preview: ProfileChart = {
    let profile = try! APICoding.decoder().decode(
      RecordingProfileRead.self, from: Data(ProfileChartPlot.previewJSON.utf8))
    let computer = ProfileComputer(id: UUID(), name: "Perdix 3", initials: "P3", position: 0)
    return ProfileChart(
      recordings: [ProfileRecording(computer: computer, start: 0, profile: profile)],
      units: .metric, cylinders: [1])
  }()
}

#Preview {
  @Previewable @State var shown = ProfileChart.preview.defaultSeries
  ProfileChartPlot(chart: .preview, shown: $shown, mode: .card(openFullScreen: {}))
    .padding()
}
