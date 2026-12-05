import OpenDivingKit
import SwiftUI

/// The legend and the control for what is plotted: a button sliding up a pane across the
/// screen's width that grids every series against every computer. A cell switches one
/// computer's series and draws it as the plot does — its colour, its computer's pattern — while
/// it is on; a computer's heading switches all of that computer's series at once.
struct ProfileSeriesGrid: View {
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
      ScrollView { grid }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        // The page stays live above the pane, so each switch shows on the plot as it is made.
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }
  }

  private var grid: some View {
    Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
      GridRow {
        Text("Series")
          .font(.headline)
        ForEach(chart.computers) { computer in
          heading(computer)
        }
      }
      Divider()
      ForEach(chart.seriesKinds, id: \.self) { kind in
        GridRow {
          Text(kind.label(chart.units))
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
          ForEach(chart.computers) { computer in
            cell(ProfileSeries(computer: computer.id, kind: kind), computer: computer)
          }
        }
      }
    }
    .padding(.horizontal)
    .padding(.top, 24)
    .padding(.bottom)
  }

  private func heading(_ computer: ProfileComputer) -> some View {
    Button {
      shown = chart.toggling(computer: computer.id, in: shown)
    } label: {
      VStack(spacing: 2) {
        Image(.diveComputer)
        Text(computer.name)
          .font(.caption)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(width: Self.cellWidth)
      .frame(minHeight: 44)
      .accentRow()
    }
    .buttonStyle(.plain)
    .accessibilityLabel(computer.name)
    .accessibilityHint("Switches all of this computer's series")
  }

  @ViewBuilder
  private func cell(_ series: ProfileSeries, computer: ProfileComputer) -> some View {
    if chart.series(of: computer.id).contains(series) {
      let isOn = shown.contains(series)
      Button {
        shown.formSymmetricDifference([series])
      } label: {
        ProfileSeriesSwatch(kind: series.kind, position: computer.position)
          .opacity(isOn ? 1 : 0.3)
          .frame(width: Self.cellWidth, height: 36)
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
      .accessibilityAddTraits(isOn ? .isSelected : [])
    } else {
      Text("—")
        .foregroundStyle(.tertiary)
        .frame(width: Self.cellWidth)
        .accessibilityLabel(series.kind.label(chart.units) + ", not recorded by " + computer.name)
    }
  }

  private static let cellWidth = 80.0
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

#Preview {
  @Previewable @State var shown = ProfileChart.preview.defaultSeries
  ProfileSeriesGrid(chart: .preview, shown: $shown)
}
