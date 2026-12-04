import OpenDivingKit
import SwiftUI

/// What a queued write sends, field by field, opened from its row on *Sync*: each field's
/// label, what is sent, and what the phone's copy holds struck through beside it where the
/// write changes it. A write that sends no fields says what it does.
struct QueuedWriteChangesScreen: View {
  let itemID: UUID
  @Environment(OutboxModel.self) private var outbox

  var body: some View {
    List {
      if let item = outbox.item(itemID) {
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
  }

  @ViewBuilder
  private func content(_ item: OutboxItem, _ changes: QueuedWriteChanges) -> some View {
    Section {
      VStack(alignment: .leading, spacing: 4) {
        Text(PendingText.title(of: item) { outbox.cachedDive($0) })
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
      } footer: {
        if changes.hasCopy {
          Text(QueuedWriteChanges.copyFooter)
        }
      }
    }
  }
}

/// One field: its label over what is sent, on the right, with the phone's copy struck through
/// on the left and an arrow between where the write changes it.
private struct ChangeRow: View {
  let row: QueuedWriteChanges.Row

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(row.label)
        .font(.caption)
        .foregroundStyle(.secondary)
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        if let before = row.before, row.changes {
          Text(before)
            .strikethrough()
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
    .accessibilityElement(children: .combine)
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
