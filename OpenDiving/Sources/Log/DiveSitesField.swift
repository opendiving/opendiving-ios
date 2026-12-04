import OpenDivingKit
import SwiftUI

/// The dive's sites in the order visited — the first is the primary — each a row of the form, so
/// it drags to a new place and swipes away, and the site finder that adds the next.
struct DiveSitesField: View {
  let model: DiveFormModel

  /// The space a field keeps between its label and what the label names, which this field's label,
  /// a row of its own, leaves to the head of the row under it.
  private static let underLabel: CGFloat = 6

  @State private var picking = false
  @Environment(Session.self) private var session

  var body: some View {
    let sites = model.values.diveSites
    FieldLabel(DiveFormField.diveSites.label)
      .listRowSeparator(.hidden, edges: .bottom)
      .listRowInset(.bottom, 0)
    SortableRows(
      items: model.binding(\.diveSites), identity: { $0 },
      title: { model.row($0, .diveSites).title },
      row: { index, ref in
        HStack {
          PickerRowLabel(row: model.row(ref, .diveSites), showsCommons: false)
          if sites.count > 1 { DragHandle() }
        }
        .listRowSeparator(index == 0 ? .hidden : .automatic, edges: .top)
        .listRowInset(.top, index == 0 ? Self.underLabel : nil)
      })
    Button(FormPicker.diveSites.placeholder(holdsSome: !sites.isEmpty)) { picking = true }
      .accentRow()
      .listRowSeparator(sites.isEmpty ? .hidden : .automatic, edges: .top)
      .listRowInset(.top, sites.isEmpty ? Self.underLabel : nil)
      .sheet(isPresented: $picking) {
        SiteFinderSheet(form: model, session: session)
      }
  }
}

#Preview {
  Form {
    DiveSitesField(model: DiveFormModel(session: DivePreviewData.session, mode: .create))
  }
  .environment(DivePreviewData.session)
}
