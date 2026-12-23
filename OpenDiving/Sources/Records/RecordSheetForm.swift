import OpenDivingKit
import SwiftUI

/// The frame every record form shares: what it says over a queued write it reopened above the
/// fields and the reason a save did not keep below them. In a sheet it has the web dialog's title
/// and *Cancel* and *Create* in teal. Pushed, as the profile's creates and a page's edit are, it is
/// laid out as the dive form is, with its save button fixed under it and any delete at its end.
struct RecordSheetForm<Content: View>: View {
  let title: String
  /// The sheet reopened a refused item or a record: its button saves the change.
  var isReopened = false
  /// The form holds something the diver put in it, which a sheet swiped down would lose without a
  /// word: it closes by *Cancel* then.
  let isChanged: Bool
  /// The name a pushed form's button creates under, the web's.
  var createLabel = "Create"
  var isPushed = false
  var note: OutboxNote?
  var saveError: String?
  var deletion: RecordDeletion?
  /// Returns whether the form is done, which closes it.
  let save: () -> Bool
  @ViewBuilder let content: Content

  @Environment(\.dismiss) private var dismiss

  var body: some View {
    if isPushed {
      form(showsSaveError: false)
        .pinnedToBottom {
          FormSaveBar(label: isReopened ? Self.saveLabel : createLabel, error: saveError) {
            if save() { dismiss() }
          }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(isChanged)
    } else {
      NavigationStack {
        form(showsSaveError: true)
          .navigationTitle(title)
          .navigationBarTitleDisplayMode(.inline)
          .toolbar {
            ToolbarItem(placement: .cancellationAction) {
              Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
              ToolbarConfirmButton(title: isReopened ? Self.saveLabel : "Create") {
                if save() { dismiss() }
              }
            }
          }
      }
      .interactiveDismissDisabled(isChanged)
    }
  }

  private static var saveLabel: String { "Save changes" }

  private func form(showsSaveError: Bool) -> some View {
    Form {
      if let note {
        OutboxNoteSection(note: note)
      }
      content
      if showsSaveError, let saveError {
        Section {
          Text(saveError).foregroundStyle(Color.danger)
        }
      }
      if let deletion {
        DeleteRecordSection(
          title: deletion.title, message: deletion.message, confirmation: deletion.confirmation,
          alternative: deletion.alternative.map { alternative in
            DeleteRecordSection.Alternative(title: alternative.title) {
              if alternative.perform() { dismiss() }
            }
          }
        ) {
          guard deletion.delete() else { return }
          // The form first: the page under it asked to go first leaves the form's pop unheard,
          // and the diver on the deleted record's page.
          dismiss()
          deletion.onDeleted()
        }
      }
    }
    .background(TapEndsTyping())
  }
}

/// What an edit form's delete says, and does. `delete` returns whether it was queued, which
/// closes the form and then tells the page it was opened from.
struct RecordDeletion {
  let title: String
  let message: String
  var confirmation = "Delete"
  /// Offered beside the delete in its confirmation; queued, it closes the form onto the page it
  /// was opened from.
  var alternative: Alternative?
  let delete: () -> Bool
  let onDeleted: () -> Void

  struct Alternative {
    let title: String
    /// Returns whether it was queued.
    let perform: () -> Bool
  }
}

#Preview {
  RecordSheetForm(
    title: "New Person", isChanged: false, note: .warning("Name is required."),
    save: { false }, content: { Text("Fields") })
}
