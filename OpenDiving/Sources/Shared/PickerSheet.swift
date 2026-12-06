import OpenDivingKit
import SwiftUI

/// The sheet a record is picked in, whichever form opens it: the rows, searched as the diver types
/// in the bar the system places, *None* where a record is held, and where one can be made a + that
/// opens the record's own sheet and picks what it creates. A picker that adds several marks each
/// row tapped instead, and its + becomes *Add N* while any is marked. A contact picker offers the
/// listings its search finds after the rows, each made a contact by its pick.
struct PickerSheet<AddSheet: View>: View {
  let title: String
  let searchPrompt: String
  let rows: (String) -> [FormPickerRow]
  /// What the server adds to the phone's rows, where it can be asked.
  var search: ((String) async -> PickerFound)?
  /// Makes a listing picked the diver's record, handing back the row the picker then holds.
  var addListing: ((ContactListing) -> Result<FormPickerRow, ListingRefused>)?
  var emptySentence: (String) -> String = {
    $0.isEmpty ? "Nothing here yet." : "Nothing found."
  }
  /// A single pick that holds a record offers *None* to clear it.
  var current: RecordRef?
  /// A tap marks a row or unmarks it, and *Add N* picks what is marked, in the order tapped.
  var picksSeveral = false
  /// What Return does with the text typed; true when it took it, and what is marked is picked
  /// with it.
  var onSubmitText: ((String) -> Bool)?
  /// A row chosen, before the sheet closes.
  var onChoose: (FormPickerRow) -> Void = { _ in }
  /// Nil where a record of the kind is not made here.
  let addLabel: String?
  @ViewBuilder let addSheet: (@escaping (RecordRef) -> Void) -> AddSheet
  let onPick: (RecordRef?) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var text = ""
  @State private var found = PickerFound()
  @State private var listingRefused: String?
  @State private var adding = false
  @State private var marked = PickerSelection()

  var body: some View {
    NavigationStack {
      let shown = rows(text)
      List {
        if current != nil {
          Button("None") { pick(nil) }
            .foregroundStyle(Color.primary)
        }
        if let listingRefused {
          FieldMessage(listingRefused)
        }
        ForEach(shown + found.rows) { row in
          let isSelected = picksSeveral ? marked.contains(row.ref) : row.ref == current
          Button {
            if picksSeveral {
              marked.toggle(row)
            } else {
              onChoose(row)
              pick(row.ref)
            }
          } label: {
            PickerRowLabel(row: row, isSelected: isSelected, showsCredit: true)
          }
          .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
        if shown.isEmpty && found.rows.isEmpty {
          Text(emptySentence(text))
            .foregroundStyle(.secondary)
        }
        if addListing != nil, !found.listings.isEmpty {
          ListingRows(listings: found.listings, take: take)
        }
      }
      .pickerListSpacing()
      .searchable(text: $text, prompt: searchPrompt)
      // *Add N* and Cancel stay reachable while the diver types.
      .searchPresentationToolbarBehavior(.avoidHidingContent)
      .onSubmit(of: .search) {
        if let onSubmitText, onSubmitText(text) {
          pickMarked()
          dismiss()
        }
      }
      .task(id: text) {
        guard let search else { return }
        found = PickerFound()
        listingRefused = nil
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        found = await search(text)
      }
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button {
            dismiss()
          } label: {
            Label("Cancel", icon: .x)
          }
        }
        if !marked.isEmpty {
          ToolbarItem(placement: .confirmationAction) {
            ToolbarConfirmButton(title: marked.addLabel) {
              pickMarked()
              dismiss()
            }
          }
        } else if let addLabel {
          ToolbarItem(placement: .primaryAction) {
            Button(addLabel, systemImage: "plus") { adding = true }
          }
        }
      }
      .sheet(isPresented: $adding) {
        addSheet { ref in
          adding = false
          pick(ref)
        }
      }
    }
  }

  private func pick(_ ref: RecordRef?) {
    onPick(ref)
    dismiss()
  }

  /// One pick makes one contact: the sheet closes on the first, and a refused one says why and
  /// holds nothing.
  private func take(_ listing: ContactListing) {
    guard let addListing else { return }
    switch addListing(listing) {
    case .success(let row):
      onChoose(row)
      pick(row.ref)
    case .failure(let refused):
      listingRefused = refused.sentence
    }
  }

  private func pickMarked() {
    for row in marked.rows {
      onChoose(row)
      onPick(row.ref)
    }
  }
}

#Preview {
  PickerSheet(
    title: "Select a person...", searchPrompt: "Search people...", rows: { _ in [] },
    emptySentence: { _ in "No people yet." },
    addLabel: "Add person...", addSheet: { _ in EmptyView() }, onPick: { _ in })
}
