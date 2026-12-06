import OpenDivingKit
import SwiftUI

/// Every series against every computer: a labelled row per series and a column per computer
/// under its heading. A cell draws its series as the plot does — its colour, its computer's
/// pattern — or, given an instant, what the series reads there. A cell switches its one series
/// and a heading all of its computer's; a computer with none shown is headed muted.
struct ProfileSeriesGrid: View {
  enum Content {
    /// A stretch of each series' line: the legend.
    case swatches
    /// What each series reads at `at`, nil before the plot has been read, a marker counting
    /// within `eventReach` milliseconds of it.
    case readings(at: Double?, eventReach: Double)
  }

  enum Style: Equatable {
    /// Every cell full size, the instant named over the labels.
    case full
    /// Beside the plot: the instant named over the computers, and each cell from small at
    /// `openness` 0, the series fitting the screen's height, to full size at 1.
    case pane(openness: Double)
  }

  /// Which rows are seen. Every part lays out every row, so two copies showing a part each
  /// share their columns to the point.
  enum Part {
    case all
    /// The rows above the rule, which name the instant and the computers.
    case header
    /// The rows under the rule.
    case rows
  }

  let chart: ProfileChart
  @Binding var shown: Set<ProfileSeries>
  let content: Content
  var style = Style.full
  var part = Part.all
  /// Told how far below the grid's top its header ends, rule included.
  var onHeaderLaidOut: ((CGFloat) -> Void)?
  /// Told how wide the column of labels is.
  var onLabelsLaidOut: ((CGFloat) -> Void)?

  @ScaledMetric(relativeTo: .caption) private var smallText = 12.0
  @ScaledMetric(relativeTo: .subheadline) private var fullText = 15.0
  @ScaledMetric(relativeTo: .caption2) private var cylinderText = 11.0
  @ScaledMetric(relativeTo: .caption) private var smallIcon = 13.0
  @ScaledMetric(relativeTo: .body) private var fullIcon = 17.0

  var body: some View {
    Grid(
      alignment: .leading, horizontalSpacing: Self.columnSpacing, verticalSpacing: grow(2, 6)
    ) {
      if isPane {
        GridRow {
          Text("Elapsed")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { onLabelsLaidOut?($0) }
            .seen(part != .rows)
          Text(elapsed ?? "—")
            .font(.system(size: grow(smallText, fullText), weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .seen(part != .rows)
            .gridCellColumns(chart.computers.count)
        }
      }
      GridRow {
        if isPane {
          Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
        } else {
          title.seen(part != .rows)
        }
        ForEach(chart.computers) { computer in
          heading(computer).seen(part != .rows)
        }
      }
      Divider()
        .seen(part != .rows)
        .onGeometryChange(for: CGFloat.self) {
          $0.frame(in: .named(Self.space)).maxY
        } action: {
          onHeaderLaidOut?($0)
        }
        .gridCellUnsizedAxes(.horizontal)
      ForEach(chart.seriesKinds, id: \.self) { kind in
        GridRow {
          Text(kind.label(chart.units))
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .seen(part != .header)
          ForEach(chart.computers) { computer in
            cell(ProfileSeries(computer: computer.id, kind: kind), computer: computer)
              .seen(part != .header)
          }
        }
      }
    }
    .coordinateSpace(.named(Self.space))
  }

  /// A computer's column, from the pane's narrowest at `openness` 0 to full width at 1.
  static func cellWidth(openness: Double) -> Double { 60 + 20 * openness }

  static let columnSpacing = 8.0

  nonisolated private static let space = "ProfileSeriesGrid"

  private var isPane: Bool {
    if case .pane = style { true } else { false }
  }

  private var openness: Double {
    if case .pane(let openness) = style { openness } else { 1 }
  }

  private var cellWidth: Double { Self.cellWidth(openness: openness) }

  /// `small` at the pane's narrowest, `full` at its widest and in the full style.
  private func grow(_ small: Double, _ full: Double) -> Double {
    small + (full - small) * openness
  }

  /// `12:34` at the instant read, nil before one is.
  private var elapsed: String? {
    guard case .readings(let at?, _) = content else { return nil }
    return DiveProfileMath.formatElapsed(milliseconds: at)
  }

  @ViewBuilder
  private var title: some View {
    switch content {
    case .swatches:
      Text("Series")
        .font(.headline)
    case .readings:
      if let elapsed {
        Text(elapsed + " elapsed")
          .font(.headline)
          .monospacedDigit()
      } else {
        Text("Touch the plot to read it")
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
    }
  }

  private func heading(_ computer: ProfileComputer) -> some View {
    let isMuted = !chart.series(of: computer.id).contains(where: shown.contains)
    return Button {
      shown = chart.toggling(computer: computer.id, in: shown)
    } label: {
      VStack(spacing: 2) {
        // Sized by its font: the generated symbols carry the medium scale only, and draw
        // nothing at small.
        Image(.diveComputer)
          .font(.system(size: grow(smallIcon, fullIcon)))
        name(computer)
        if isReading { key(computer) }
      }
      .frame(width: cellWidth)
      .frame(minHeight: grow(0, 44))
      .foregroundStyle(isMuted ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.accentText))
    }
    .buttonStyle(.plain)
    .accessibilityLabel(computer.name)
    .accessibilityValue(isMuted ? "Nothing shown" : "")
    .accessibilityHint("Switches all of this computer's series")
  }

  @ViewBuilder
  private func name(_ computer: ProfileComputer) -> some View {
    let name = Text(computer.name).font(.caption)
    if isPane {
      // On one line, so the header holds its height as the pane opens, and at the one size it
      // settles at: `minimumScaleFactor` fits it to the full column whatever the openness, and
      // never to a height the grid squeezes it to.
      ZStack {
        Text(computer.initials).font(.caption).opacity(1 - openness)
        name.lineLimit(1).minimumScaleFactor(0.5)
          .fixedSize(horizontal: false, vertical: true)
          .frame(width: Self.cellWidth(openness: 1))
          .opacity(openness)
      }
    } else {
      name.multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
  }

  /// The pattern a computer's lines are drawn in, as the key to which curve is whose where the
  /// cells say what they read rather than draw it.
  private func key(_ computer: ProfileComputer) -> some View {
    ProfileSeriesSwatch(
      kind: .channel(.depth), position: computer.position, color: Color(.secondaryLabel)
    )
    .frame(width: 28, height: 4)
  }

  private var isReading: Bool {
    if case .readings = content { true } else { false }
  }

  @ViewBuilder
  private func cell(_ series: ProfileSeries, computer: ProfileComputer) -> some View {
    let isOn = shown.contains(series)
    switch content {
    case .swatches:
      if chart.series(of: computer.id).contains(series) {
        switchCell(series, computer: computer, isOn: isOn, value: nil) {
          ProfileSeriesSwatch(kind: series.kind, position: computer.position)
            .opacity(isOn ? 1 : 0.3)
        }
      } else {
        unrecorded(series, computer: computer)
      }
    case .readings(let at, let eventReach):
      if let reading = chart.reading(of: series, at: at, eventReach: eventReach) {
        switchCell(series, computer: computer, isOn: isOn, value: spoken(reading)) {
          readingView(reading, kind: series.kind, isOn: isOn)
            .padding(.vertical, grow(0, 4))
        }
      } else {
        unrecorded(series, computer: computer)
      }
    }
  }

  private func switchCell(
    _ series: ProfileSeries, computer: ProfileComputer, isOn: Bool, value: String?,
    @ViewBuilder label: () -> some View
  ) -> some View {
    let shape = RoundedRectangle(cornerRadius: grow(6, 8))
    return Button {
      shown.formSymmetricDifference([series])
    } label: {
      label()
        .frame(width: cellWidth)
        .frame(minHeight: grow(22, 36))
        .background(shape.fill(isOn ? Color(.tertiarySystemFill) : .clear))
        .overlay(shape.strokeBorder(Color(.separator), lineWidth: isOn ? 0 : 1))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(series.kind.label(chart.units) + ", " + computer.name)
    .accessibilityValue(value ?? "")
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }

  private func unrecorded(_ series: ProfileSeries, computer: ProfileComputer) -> some View {
    Text("—")
      .font(.system(size: grow(smallText, fullText)))
      .foregroundStyle(.tertiary)
      .frame(width: cellWidth)
      .accessibilityLabel(series.kind.label(chart.units) + ", not recorded by " + computer.name)
  }

  /// A series' reading in its channel's colour while it is plotted, and grey while it is not.
  /// What only a full-size cell has room for — a cylinder's name, a marker's words — grows in
  /// with the cell.
  @ViewBuilder
  private func readingView(_ reading: ProfileSeriesReading, kind: ProfileSeries.Kind, isOn: Bool)
    -> some View
  {
    switch reading {
    case .values(let values):
      VStack(spacing: 0) {
        ForEach(values) { value in
          if let cylinder = value.cylinder, openness >= Self.grownIn {
            Text(cylinder)
              .font(.system(size: cylinderText * openness))
              .foregroundStyle(.secondary)
              .opacity(openness)
          }
          Text(value.text ?? "—")
            .font(.system(size: grow(smallText, fullText), weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(
              value.text == nil
                ? AnyShapeStyle(.tertiary)
                : isOn ? AnyShapeStyle(kind.color) : AnyShapeStyle(.secondary))
        }
      }
    case .marker(let event?):
      HStack(spacing: 4 * openness) {
        Image(systemName: event.systemImage)
          .imageScale(.small)
          .foregroundStyle(isOn ? AnyShapeStyle(event.color) : AnyShapeStyle(.secondary))
        if openness >= Self.grownIn {
          Text(event.text)
            .font(.system(size: smallText * openness))
            .lineLimit(2)
            .foregroundStyle(isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .opacity(openness)
        }
      }
      .padding(.horizontal, 4 * openness)
    case .marker(nil):
      Text("—")
        .font(.system(size: grow(smallText, fullText)))
        .foregroundStyle(.tertiary)
    }
  }

  /// How open the pane is before a full-size cell's extras start growing in.
  private static let grownIn = 0.1

  private func spoken(_ reading: ProfileSeriesReading) -> String {
    switch reading {
    case .values(let values):
      values.map { value in
        [value.cylinder, value.text ?? "no reading"].compactMap(\.self).joined(separator: " ")
      }.joined(separator: ", ")
    case .marker(let event): event?.text ?? "no marker near"
    }
  }
}

extension View {
  /// Seen or not, laid out either way.
  fileprivate func seen(_ isSeen: Bool) -> some View {
    opacity(isSeen ? 1 : 0)
      .allowsHitTesting(isSeen)
      .accessibilityHidden(!isSeen)
  }
}

extension ProfileSeries.Kind {
  /// The channel's colour; a marker's own varies, so the kind has a neutral one.
  fileprivate var color: Color {
    switch self {
    case .channel(let channel): channel.color
    case .markers: Color(.secondaryLabel)
    }
  }
}

/// A sample of a series as the plot draws it: a stretch of line in the channel's colour and the
/// computer's pattern, or a marker's glyph.
struct ProfileSeriesSwatch: View {
  let kind: ProfileSeries.Kind
  let position: Int
  /// In place of the channel's colour, for a key to the pattern alone.
  var color: Color?

  var body: some View {
    switch kind {
    case .channel(let channel):
      Canvas { context, size in
        let inset = min(6, size.width / 8)
        var path = Path()
        path.move(to: CGPoint(x: inset, y: size.height / 2))
        path.addLine(to: CGPoint(x: size.width - inset, y: size.height / 2))
        context.stroke(
          path, with: .color(color ?? channel.color),
          // A little heavier than the plot's line, its pattern scaled with it.
          style: StrokeStyle(
            lineWidth: 2, lineCap: .round,
            dash: channel.dash(position: position).map { CGFloat($0 * 2 / 1.5) }))
      }
    case .markers:
      Image(systemName: "triangle.fill")
        .imageScale(.small)
        .foregroundStyle(Color(.secondaryLabel))
    }
  }
}

#Preview("Swatches") {
  @Previewable @State var shown = ProfileChart.preview.defaultSeries
  ProfileSeriesGrid(chart: .preview, shown: $shown, content: .swatches)
    .padding()
}

#Preview("Readings") {
  @Previewable @State var shown = ProfileChart.preview.defaultSeries
  VStack(spacing: 32) {
    ProfileSeriesGrid(
      chart: .preview, shown: $shown, content: .readings(at: 1_800_000, eventReach: 30_000))
    ProfileSeriesGrid(
      chart: .preview, shown: $shown, content: .readings(at: 1_800_000, eventReach: 30_000),
      style: .pane(openness: 0)
    )
    .fixedSize()
  }
  .padding()
}
