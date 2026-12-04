import OpenDivingKit
import SwiftUI

/// The drafts a new form offers before it is touched — the server's and the phone's alike —
/// each by its start or *Untitled draft* and when it last changed. A swipe left or the row's
/// menu discards one, once confirmed.
struct DiveDraftChooser: View {
  let rows: [DiveDraftRowContent]
  let onPick: (RecordRef) -> Void
  let onDiscard: (RecordRef) -> Void

  @State private var discarding: DiveDraftRowContent?

  var body: some View {
    Section("Continue a Draft") {
      ForEach(rows) { row in
        self.row(row)
      }
    }
  }

  private func row(_ row: DiveDraftRowContent) -> some View {
    Button {
      onPick(row.ref)
    } label: {
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          Text(row.title).foregroundStyle(Color.primary)
          if row.isPending { PendingMark() }
        }
        Group {
          if let site = row.site { Text(site) }
          Text(row.changed)
        }
        .font(.subheadline)
        .foregroundStyle(Color.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      // The list's own insets, which the row takes over.
      .padding(.horizontal, 16)
      .padding(.vertical, 15)
      .contentShape(.rect)
    }
    .buttonStyle(PlainRowButtonStyle())
    // A swipe slides the row on the cell's own fill.
    .background(Color(.secondarySystemGroupedBackground))
    .contextMenu {
      Button("Discard", systemImage: "trash", role: .destructive) { discarding = row }
    }
    // The gear service list's swipe rather than the list's own, which draws its button apart
    // from the row.
    .rowSwipeActions(trailing: [
      RowSwipeAction(title: "Discard", image: Image(systemName: "trash"), fill: .dangerFill) {
        discarding = row
      }
    ])
    .rowConfirmation(DiveFormModel.discardDraftTitle, for: row, confirming: $discarding) { row in
      Button("Discard", role: .destructive) { onDiscard(row.ref) }
    } message: { _ in
      Text(DiveFormModel.discardDraftMessage)
    }
    // The row draws its own insets, so its fill reaches the cell's edges.
    .listRowInsets(EdgeInsets())
  }
}

#Preview {
  Form {
    DiveDraftChooser(rows: []) { _ in
    } onDiscard: { _ in
    }
  }
}
