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

  enum Style {
    /// Labelled, each computer named in full, and every cell a switch.
    case full
    /// The values alone under each computer's initials, for a column beside the plot. Nothing
    /// in it switches: the column opens as a whole.
    case compact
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

  var body: some View {
    Grid(
      alignment: style == .full ? .leading : .trailing, horizontalSpacing: 8,
      verticalSpacing: style == .full ? 6 : 4
    ) {
      if style == .compact {
        GridRow {
          Text(elapsed ?? "—")
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .seen(part != .rows)
            .gridCellColumns(chart.computers.count)
        }
      }
      GridRow {
        if style == .full { title.seen(part != .rows) }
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
          if style == .full {
            Text(kind.label(chart.units))
              .font(.subheadline)
              .fixedSize(horizontal: false, vertical: true)
              .frame(maxWidth: .infinity, alignment: .leading)
              .seen(part != .header)
          }
          ForEach(chart.computers) { computer in
            cell(ProfileSeries(computer: computer.id, kind: kind), computer: computer)
              .seen(part != .header)
          }
        }
      }
    }
    .coordinateSpace(.named(Self.space))
  }

  nonisolated private static let space = "ProfileSeriesGrid"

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

  @ViewBuilder
  private func heading(_ computer: ProfileComputer) -> some View {
    let isMuted = !chart.series(of: computer.id).contains(where: shown.contains)
    let color = isMuted ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.accentText)
    switch style {
    case .full:
      Button {
        shown = chart.toggling(computer: computer.id, in: shown)
      } label: {
        VStack(spacing: 2) {
          Image(.diveComputer)
          Text(computer.name)
            .font(.caption)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
          if isReading { key(computer) }
        }
        .frame(width: Self.cellWidth)
        .frame(minHeight: 44)
        .foregroundStyle(color)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(computer.name)
      .accessibilityValue(isMuted ? "Nothing shown" : "")
      .accessibilityHint("Switches all of this computer's series")
    case .compact:
      VStack(alignment: .trailing, spacing: 2) {
        HStack(spacing: 2) {
          // Unscaled: the generated symbols carry the medium scale only, and draw nothing at small.
          Image(.diveComputer)
          Text(computer.initials)
            .lineLimit(1)
        }
        .font(.caption)
        .fontWeight(.semibold)
        key(computer)
      }
      .foregroundStyle(color)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(computer.name)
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
        if style == .full {
          switchCell(series, computer: computer, isOn: isOn, value: spoken(reading)) {
            readingView(reading, kind: series.kind, isOn: isOn)
              .padding(.vertical, 4)
          }
        } else {
          readingView(reading, kind: series.kind, isOn: isOn)
            // Wide enough for most readings, so the column holds still under a moving finger.
            .frame(minWidth: Self.compactWidth, alignment: .trailing)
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
    Button {
      shown.formSymmetricDifference([series])
    } label: {
      label()
        .frame(width: Self.cellWidth)
        .frame(minHeight: 36)
        .background(
          RoundedRectangle(cornerRadius: 8)
            .fill(isOn ? Color(.tertiarySystemFill) : .clear)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 8)
            .strokeBorder(Color(.separator), lineWidth: isOn ? 0 : 1)
        )
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(series.kind.label(chart.units) + ", " + computer.name)
    .accessibilityValue(value ?? "")
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }

  @ViewBuilder
  private func unrecorded(_ series: ProfileSeries, computer: ProfileComputer) -> some View {
    Text("—")
      .font(style == .full ? .body : .caption)
      .foregroundStyle(.tertiary)
      .frame(width: style == .full ? Self.cellWidth : nil)
      .accessibilityLabel(series.kind.label(chart.units) + ", not recorded by " + computer.name)
  }

  /// A series' reading in its channel's colour while it is plotted, and grey while it is not.
  @ViewBuilder
  private func readingView(_ reading: ProfileSeriesReading, kind: ProfileSeries.Kind, isOn: Bool)
    -> some View
  {
    switch reading {
    case .values(let values):
      VStack(alignment: style == .full ? .center : .trailing, spacing: 0) {
        ForEach(values) { value in
          if style == .full, let cylinder = value.cylinder {
            Text(cylinder)
              .font(.caption2)
              .foregroundStyle(.secondary)
          }
          Text(value.text ?? "—")
            .font(style == .full ? .subheadline : .caption)
            .fontWeight(.semibold)
            .monospacedDigit()
            .lineLimit(1)
            .foregroundStyle(
              value.text == nil
                ? AnyShapeStyle(.tertiary)
                : isOn ? AnyShapeStyle(kind.color) : AnyShapeStyle(.secondary))
        }
      }
    case .marker(let event?):
      HStack(spacing: 4) {
        Image(systemName: event.systemImage)
          .imageScale(.small)
          .foregroundStyle(isOn ? AnyShapeStyle(event.color) : AnyShapeStyle(.secondary))
        if style == .full {
          Text(event.text)
            .font(.caption)
            .lineLimit(2)
            .foregroundStyle(isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
        }
      }
      .padding(.horizontal, style == .full ? 4 : 0)
    case .marker(nil):
      Text("—")
        .font(style == .full ? .subheadline : .caption)
        .foregroundStyle(.tertiary)
    }
  }

  private func spoken(_ reading: ProfileSeriesReading) -> String {
    switch reading {
    case .values(let values):
      values.map { value in
        [value.cylinder, value.text ?? "no reading"].compactMap(\.self).joined(separator: " ")
      }.joined(separator: ", ")
    case .marker(let event): event?.text ?? "no marker near"
    }
  }

  private static let cellWidth = 80.0
  private static let compactWidth = 56.0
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
      style: .compact
    )
    .fixedSize()
  }
  .padding()
}
