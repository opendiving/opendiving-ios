import OpenDivingKit
import SwiftUI

/// The web's *Merge dives* dialog, as a sheet over a dive's page: the server's run of dives around
/// this one, the likely pieces of it checked, what the checked dives become, and *Merge*, which
/// cannot be undone. The sheet itself is the confirmation, as the dialog is: it says what moves and
/// what is deleted. `onMerged` hears the merge as the sheet closes.
struct DiveMergeSheet: View {
  @State var model: DiveMergeModel
  let onMerged: (DiveMergeResult) -> Void

  @Environment(\.dismiss) private var dismiss

  /// The gaps the form this sheet was laid out against left between two sections and above a
  /// section's header, measured on iOS 26 and 27. Not `ListSectionSpacing.form`: sections with no
  /// header or footer kept 35 there.
  private static let sectionSpacing: CGFloat = 35
  private static let headerSpacing: CGFloat = 28

  // Cards on a scroll view rather than a form, which clips a row to its section's corners and so
  // would round the first and last dive's tile unlike the others.
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          DiveMergePreviewView(preview: model.preview)
            .formCard()
          VStack(alignment: .leading, spacing: 0) {
            if let day = model.day {
              SectionTitle(title: day)
                .padding(.bottom, 10)
            }
            DiveMergeList(rows: model.rows) { model.toggle($0) }
              .disabled(model.isMerging)
            if let consequences = model.consequences {
              Text(consequences)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.top, 7)
            }
          }
          .padding(.top, model.day == nil ? Self.sectionSpacing : Self.headerSpacing)
          if let error = model.mergeError {
            Text(error)
              .foregroundStyle(Color.danger)
              .formCard()
              .padding(.top, Self.sectionSpacing)
          }
        }
        .padding(.horizontal, 16)
        .padding(.top, Self.sectionSpacing)
        .padding(.bottom, 20)
      }
      .background(Color(.systemGroupedBackground))
      .navigationTitle("Merge Dives")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
            .disabled(model.isMerging)
        }
        ToolbarItem(placement: .confirmationAction) {
          ToolbarConfirmButton(title: "Merge") {
            Task {
              guard let result = await model.merge() else { return }
              dismiss()
              onMerged(result)
            }
          }
          .disabled(!model.canMerge)
        }
      }
      .interactiveDismissDisabled(model.isMerging)
    }
  }
}

/// The dives as tiles with the surface time between each two, on a thread from tick to tick, and
/// across a rule where the server starts or stops thinking the dives one.
private struct DiveMergeList: View {
  let rows: [DiveMergeRow]
  let toggle: (UUID) -> Void

  var body: some View {
    VStack(spacing: 0) {
      ForEach(rows) { row in
        if row.isBoundary {
          BoundaryGap(surface: row.surfaceBefore)
        } else if row.id != rows.first?.id {
          ThreadGap(surface: row.surfaceBefore)
        }
        DiveMergeRowView(row: row) { toggle(row.id) }
      }
    }
  }
}

/// One dive of the list: a tick, its number and start, its time and depth at the end, its
/// computer under them where there are several and how far its clock read apart, on a tile of its
/// own. The dive the sheet was opened from is ticked and cannot be unticked.
private struct DiveMergeRowView: View {
  let row: DiveMergeRow
  let toggle: () -> Void

  static let inset: CGFloat = 16
  /// The tick's column at the default text size; it grows with the tick's `.title2`.
  static let tickColumn: CGFloat = 28
  static let tickSpacing: CGFloat = 12

  @ScaledMetric(relativeTo: .title2) private var tickWidth = Self.tickColumn

  var body: some View {
    if row.isCurrent {
      tile
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel + ", this dive")
        .accessibilityAddTraits(.isSelected)
    } else {
      Button(action: toggle) { tile }
        .buttonStyle(.plain)
        .accessibilityLabel(row.accessibilityLabel)
        .accessibilityAddTraits(row.isChecked ? .isSelected : [])
    }
  }

  private var tile: some View {
    HStack(spacing: Self.tickSpacing) {
      tick
        .font(.title2)
        .frame(width: tickWidth)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        // Time and depth at the line's end, and under it where a start on another day or a large
        // text size leaves no room.
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            title
            Spacer(minLength: 8)
            badge
            secondary(row.figures)
          }
          VStack(alignment: .leading, spacing: 2) {
            title
            badge
            secondary(row.figures)
          }
        }
        if let device = row.device { secondary(device) }
        if let clock = row.clock { secondary(clock) }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.horizontal, Self.inset)
    .padding(.vertical, 8)
    .frame(minHeight: 44)
    .background(Color(.secondarySystemGroupedBackground), in: .formSection)
    .contentShape(.rect)
  }

  @ViewBuilder private var tick: some View {
    if row.isChecked {
      Image(systemName: "checkmark.circle.fill")
        .foregroundStyle(.white, row.isCurrent ? Color(.tertiaryLabel) : Color.brandTeal)
    } else {
      Image(systemName: "circle")
        .foregroundStyle(Color(.tertiaryLabel))
    }
  }

  private var title: some View {
    Text(row.number + " · " + row.start).fontWeight(.semibold)
  }

  @ViewBuilder private var badge: some View {
    if row.isCurrent {
      Text("This dive")
        .font(.caption.weight(.medium))
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .foregroundStyle(.secondary)
        .background(Color(.tertiarySystemFill), in: .capsule)
    }
  }

  private func secondary(_ text: String) -> some View {
    Text(text)
      .font(.subheadline)
      .foregroundStyle(.secondary)
  }
}

/// The surface time between two dives, on a thread from tick to tick; a short length of thread
/// alone where the dives overlap.
private struct ThreadGap: View {
  let surface: String?

  @ScaledMetric(relativeTo: .title2) private var tickWidth = DiveMergeRowView.tickColumn

  var body: some View {
    Group {
      if let surface {
        Text(surface)
          .font(.caption)
          .foregroundStyle(.secondary)
          .padding(.vertical, 4)
      } else {
        Color.clear.frame(height: 8)
      }
    }
    .padding(
      .leading,
      DiveMergeRowView.inset + tickWidth + DiveMergeRowView.tickSpacing
    )
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(alignment: .leading) {
      Rectangle()
        .fill(Color(.separator))
        .frame(width: 1.5)
        .padding(.leading, DiveMergeRowView.inset + (tickWidth - 1.5) / 2)
    }
  }
}

/// The surface time where the server starts or stops thinking the dives one, across a rule, so the
/// break does not rest on colour.
private struct BoundaryGap: View {
  let surface: String?

  @Environment(\.displayScale) private var displayScale

  var body: some View {
    HStack(spacing: 8) {
      rule
      if let surface {
        Text(surface)
          .font(.caption)
          .foregroundStyle(.secondary)
          .fixedSize()
      }
      rule
    }
    .padding(.vertical, 12)
  }

  private var rule: some View {
    Rectangle()
      .fill(Color(.separator))
      .frame(height: 1 / displayScale)
  }
}

extension View {
  /// A form's section of one row: a row's insets, fill and corners.
  fileprivate func formCard() -> some View {
    padding(.horizontal, 16)
      .padding(.vertical, 15)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(Color(.secondarySystemGroupedBackground), in: .formSection)
  }
}

#Preview {
  Text("Dive")
    .sheet(isPresented: .constant(true)) {
      if let model = DiveMergeModel(
        session: DivePreviewData.session, candidates: DivePreviewData.mergeCandidates,
        diveUUID: DivePreviewData.diveUUID)
      {
        DiveMergeSheet(model: model) { _ in }
      }
    }
}
