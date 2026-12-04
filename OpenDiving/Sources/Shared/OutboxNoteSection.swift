import OpenDivingKit
import SwiftUI

/// What a form reopened on a queued write says above its fields: for a write whose last try
/// found no server, that the phone is offline or, with a route, that the server could not be
/// reached, following the route while the form is open; otherwise the server's sentence as a
/// warning.
struct OutboxNoteSection: View {
  let note: OutboxNote
  @Environment(Session.self) private var session

  var body: some View {
    Section {
      switch note {
      case .unreachable:
        let words = OutboxText.waiting(hasRoute: session.hasRoute)
        Label {
          VStack(alignment: .leading, spacing: 4) {
            Text(words.title).bold()
            Text(words.detail)
              .foregroundStyle(.secondary)
          }
        } icon: {
          Image(systemName: session.hasRoute ? "icloud.slash" : "wifi.slash")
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
    OutboxNoteSection(note: .unreachable)
    OutboxNoteSection(note: .warning("A dive site of this name exists."))
  }
  .environment(DivePreviewData.session)
}
