import OpenDivingKit
import SwiftUI

/// The scrubber's readings at one instant, over the plot on the dive page: a column of values per
/// computer — a dash where its line recorded nothing in reach, and headed only where there are
/// two — grouped by the graph they come from, then each row's label, with the marker under the
/// finger below a rule.
struct ProfileReadoutTableView: View {
  let table: ProfileReadoutTable
  /// `12:34`.
  let elapsed: String
  /// The marker under the finger, and what it says.
  let marker: (event: ProfileChartEvent, text: String)?

  var body: some View {
    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 2) {
      GridRow {
        Text(elapsed + " elapsed")
          .font(.caption)
          .foregroundStyle(.secondary)
          .gridCellColumns(columnCount)
      }
      if table.columns.count > 1 {
        GridRow {
          ForEach(table.columns) { computer in
            heading(computer)
              .gridColumnAlignment(.trailing)
          }
          Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
        }
      }
      ForEach(Array(table.groups.enumerated()), id: \.offset) { index, group in
        if index > 0 { Divider().gridCellColumns(columnCount).gridCellUnsizedAxes(.horizontal) }
        ForEach(group) { row in
          GridRow {
            ForEach(Array(row.cells.enumerated()), id: \.offset) { _, cell in
              value(cell, channel: row.channel)
                .gridColumnAlignment(.trailing)
            }
            Text(row.label)
              .foregroundStyle(
                row.cells.contains { $0?.sample != nil }
                  ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))
          }
        }
      }
      if let marker {
        Divider().gridCellColumns(columnCount).gridCellUnsizedAxes(.horizontal)
        GridRow {
          Image(systemName: marker.event.systemImage)
            .imageScale(.small)
            .foregroundStyle(marker.event.color)
          Text(marker.text)
            .fontWeight(.semibold)
            .foregroundStyle(marker.event.color)
            .fixedSize(horizontal: false, vertical: true)
            .gridCellColumns(columnCount - 1)
        }
      }
    }
    .font(.footnote)
  }

  private var columnCount: Int { table.columns.count + 1 }

  private func heading(_ computer: ProfileComputer) -> some View {
    VStack(alignment: .trailing, spacing: 2) {
      HStack(spacing: 2) {
        // Unscaled: the generated symbols carry the medium scale only, and draw nothing at small.
        Image(.diveComputer)
        Text(computer.initials)
          .lineLimit(1)
      }
      .fontWeight(.semibold)
      ProfileComputerKey(position: computer.position)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(computer.name)
  }

  @ViewBuilder
  private func value(_ cell: ProfileReadout?, channel: ProfileChannel) -> some View {
    if let cell {
      Text(cell.sample?.text ?? "—")
        .fontWeight(.semibold)
        .monospacedDigit()
        .foregroundStyle(
          cell.sample == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(channel.color))
    } else {
      Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
    }
  }
}

#Preview {
  let chart = ProfileChart.preview
  let layout = chart.layout(showing: chart.defaultSeries)
  ProfileReadoutTableView(
    table: layout.readoutTable(at: 600_000),
    elapsed: DiveProfileMath.formatElapsed(milliseconds: 600_000),
    marker: chart.events.first.map { (event: $0, text: layout.markerText($0)) }
  )
  .padding()
}
