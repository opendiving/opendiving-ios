import OpenDivingKit
import SwiftUI

/// One record picked from what the phone holds — a dive centre, an instructor, a place to stay
/// — as the web's comboboxes pick one, in the sheet every form's pickers share.
struct RecordPicker<Row: LookupRow, NewSheet: View>: View {
  /// Whose words it uses where the form has none of its own.
  let picker: FormPicker
  let label: String
  let placeholder: String
  var searchPrompt: String?
  let addLabel: String
  let rows: [Row]
  @Binding var selection: RecordRef?
  /// On one line, as a select is, for a value short enough to sit beside its label.
  var isInline = false
  /// A contact picker's: the roles a listing picked here is made a contact with, beside its own.
  /// Nil offers no listings.
  var listingRoles: [String]?
  /// The sheet that makes a new record, handed what to do with its ref.
  let newSheet: (@escaping (RecordRef) -> Void) -> NewSheet

  @Environment(Session.self) private var session
  @State private var picking = false

  var body: some View {
    Group {
      if isInline {
        SelectRow(
          title: label, value: selected?.title ?? placeholder,
          isPending: selected?.isPending ?? false
        ) { picking = true }
      } else {
        PickerFieldRow(title: label, row: selected, prompt: placeholder) { picking = true }
      }
    }
    .sheet(isPresented: $picking) {
      PickerSheet(
        title: placeholder, searchPrompt: searchPrompt ?? picker.searchPrompt,
        rows: { LookupsModel.matching(rows, $0).map(FormPickerRow.init) },
        search: listingRoles.map { _ in
          { PickerFound(listings: await ContactListings.search($0, session: session)) }
        },
        addListing: listingRoles.map { roles in
          { ContactListings.add($0, roles: roles, to: OutboxModel(session: session)) }
        },
        emptySentence: { _ in picker.emptySentence(hasRecords: !rows.isEmpty) },
        current: selection, addLabel: addLabel, addSheet: newSheet, onPick: { selection = $0 })
    }
  }

  private var selected: FormPickerRow? {
    selection.map { ref in
      rows.first { $0.ref == ref }.map(FormPickerRow.init)
        ?? FormPickerRow(ref: ref, title: picker.unnamed)
    }
  }
}

#Preview {
  @Previewable @State var selection: RecordRef?
  NavigationStack {
    Form {
      RecordPicker(
        picker: .contact, label: "Dive center", placeholder: "Select a dive center...",
        addLabel: "Add dive center...",
        rows: [PersonLookupItem](), selection: $selection
      ) { _ in Text("New") }
    }
  }
  .environment(Session.stub(transport: StubTransport(routes: [:])))
}
