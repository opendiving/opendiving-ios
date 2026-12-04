import OpenDivingKit
import SwiftUI

/// What a queued write sends, field by field, opened from its row on *Sync*: each field's
/// label, what the phone's copy holds, and what is sent. A write that sends no fields says what
/// it does. *Edit* opens what the row's own *Edit* does, and *Discard changes* below the fields
/// discards the write, once confirmed, and returns to *Sync*.
struct QueuedWriteChangesScreen: View {
  let itemID: UUID
  @Environment(OutboxModel.self) private var outbox
  @Environment(\.dismiss) private var dismiss
  @State private var route: PendingRoute?
  @State private var sheet: PendingSheet?

  var body: some View {
    let item = outbox.item(itemID)
    List {
      if let item {
        content(item, outbox.changes(item))
      } else {
        Section {
          Text(QueuedWriteChanges.gone)
            .foregroundStyle(.secondary)
        }
      }
    }
    .navigationTitle(QueuedWriteChanges.title)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      if let edit = item.flatMap(PendingScreen.edit) {
        ToolbarItem(placement: .topBarTrailing) {
          Button {
            route = edit.route
            sheet = edit.sheet
          } label: {
            Label("Edit", systemImage: "pencil")
          }
        }
      }
    }
    .navigationDestination(item: $route) { $0.destination }
    .sheet(item: $sheet) { sheet in
      sheet.view { _ in self.sheet = nil }
    }
  }

  @ViewBuilder
  private func content(_ item: OutboxItem, _ changes: QueuedWriteChanges) -> some View {
    Section {
      VStack(alignment: .leading, spacing: 4) {
        Text(PendingScreen.title(of: item, outbox))
          .font(.headline)
        Text(PendingText.queued(item.queuedAt))
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
    if let note = changes.note {
      Section {
        Text(note)
          .foregroundStyle(.secondary)
      }
    }
    if !changes.rows.isEmpty {
      Section {
        ForEach(changes.rows) { row in
          ChangeRow(row: row)
        }
      }
    }
    if item.isDiscardable {
      DeleteRecordSection(
        title: QueuedWriteChanges.discard, message: PendingScreen.discardMessage(item, outbox),
        confirmation: "Discard"
      ) {
        outbox.discard(item.id)
        dismiss()
      }
    }
  }
}

/// One field: its label over the phone's copy on the left, struck through where the write
/// changes it, an arrow, and what is sent on the right. An empty value reads as a dash; with no
/// copy on the phone, what is sent stands alone.
private struct ChangeRow: View {
  let row: QueuedWriteChanges.Row

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(row.label)
        .font(.caption)
        .foregroundStyle(.secondary)
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        if let before = row.before {
          Text(before)
            .strikethrough(row.changes && before != QueuedWriteChanges.empty)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
          Image(systemName: "arrow.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
        }
        Text(row.after)
          .multilineTextAlignment(.trailing)
          .frame(maxWidth: .infinity, alignment: .trailing)
      }
    }
    .padding(.vertical, 2)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(row.spoken)
  }
}

#Preview {
  let session = DivePreviewData.session
  NavigationStack {
    QueuedWriteChangesScreen(itemID: UUID())
  }
  .environment(session)
  .environment(OutboxModel(session: session))
}
