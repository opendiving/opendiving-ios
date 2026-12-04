import OpenDivingKit
import SwiftUI

/// What a form reopened on a queued write says above its fields: that the phone is offline and
/// what then happens to the changes, or the server's sentence as a warning.
struct OutboxNoteSection: View {
  let note: OutboxNote

  var body: some View {
    Section {
      switch note {
      case .offline:
        Label {
          VStack(alignment: .leading, spacing: 4) {
            Text(OutboxText.offline).bold()
            Text(OutboxText.offlineDetail)
              .foregroundStyle(.secondary)
          }
        } icon: {
          Image(systemName: "wifi.slash")
            .foregroundStyle(.secondary)
        }
      case .warning(let sentence):
        Label(sentence, systemImage: "exclamationmark.triangle")
          .foregroundStyle(Color.danger)
      }
    }
  }
}

#Preview {
  Form {
    OutboxNoteSection(note: .offline)
    OutboxNoteSection(note: .warning("A dive site of this name exists."))
  }
}
