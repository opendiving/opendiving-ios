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

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Text(DiveMergeText.intro)
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        Section {
          DiveMergePreviewView(preview: model.preview)
        }
        Section {
          ForEach(model.rows) { row in
            DiveMergeRowView(row: row) { model.toggle(row.id) }
          }
        } header: {
          if let day = model.day { Text(day) }
        } footer: {
          if let consequences = model.consequences { Text(consequences) }
        }
        .disabled(model.isMerging)
        if let error = model.mergeError {
          Section {
            Text(error).foregroundStyle(Color.danger)
          }
        }
      }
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

/// One dive of the list: the surface time above it, then a tick, its number and start with its time
/// and depth at the end, and its computer under them where there are several. The dive the sheet
/// was opened from is ticked and cannot be unticked.
private struct DiveMergeRowView: View {
  let row: DiveMergeRow
  let toggle: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if let surface = row.surfaceBefore {
        // Where the server stops thinking the dives one, heavier, so it does not rest on colour.
        Text(surface)
          .font(row.isBoundary ? .footnote.weight(.semibold) : .footnote)
          .foregroundStyle(row.isBoundary ? .primary : .secondary)
      }
      if row.isCurrent {
        line
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(row.accessibilityLabel + ", this dive")
          .accessibilityAddTraits(.isSelected)
      } else {
        Button(action: toggle) { line }
          .buttonStyle(.plain)
          .accessibilityLabel(row.accessibilityLabel)
          .accessibilityAddTraits(row.isChecked ? .isSelected : [])
      }
    }
    // Every separator from the row's edge, whether a surface time or the tick leads it.
    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
  }

  private var line: some View {
    HStack(spacing: 12) {
      Group {
        if row.isChecked {
          Image(systemName: "checkmark.circle.fill")
            .foregroundStyle(.white, row.isCurrent ? Color(.tertiaryLabel) : Color.brandTeal)
        } else {
          Image(systemName: "circle")
            .foregroundStyle(Color(.tertiaryLabel))
        }
      }
      .font(.title2)
      .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        // Time and depth at the line's end, and under it where a start on another day or a large
        // text size leaves no room.
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            heading
            Spacer(minLength: 8)
            secondary(row.figures)
          }
          VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) { heading }
            secondary(row.figures)
          }
        }
        if let device = row.device { secondary(device) }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .frame(minHeight: 44)
    .contentShape(.rect)
  }

  @ViewBuilder private var heading: some View {
    Text(row.number).fontWeight(.medium)
    Text(row.start)
    if row.isCurrent {
      Text("This dive")
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
    }
  }

  private func secondary(_ text: String) -> some View {
    Text(text)
      .font(.subheadline)
      .foregroundStyle(.secondary)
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
