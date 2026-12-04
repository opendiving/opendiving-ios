import OpenDivingKit
import SwiftUI

/// The account's units in a sheet from the bottom, as *Preferences* offers them, which a long
/// press on a unit toggle opens: *Save* sets them and switches every toggle to them.
struct UnitPreferencesSheet: View {
  @Environment(Session.self) private var session

  var body: some View {
    UnitPreferencesForm(model: UnitPreferencesModel(session: session))
  }
}

private struct UnitPreferencesForm: View {
  @State var model: UnitPreferencesModel

  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    NavigationStack {
      Form {
        UnitChoiceSections(
          units: model.units, isSaving: model.write.isSaving, showsHeader: false
        ) { system in
          model.chooseAll(system)
        } choose: { family, system in
          model.units[family] = system
        } footer: {
          VStack(alignment: .leading, spacing: 8) {
            if let failure = model.write.failure {
              FieldMessage(failure)
            }
            Text(UnitsText.toggleSheetDescription)
          }
        }
        .needsServer()
      }
      // The bar ends 10 points below its buttons, so the toggle sits as far under them as the
      // families sit under its units.
      .contentMargins(.top, 8, for: .scrollContent)
      .navigationTitle("Units")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
            .disabled(model.write.isSaving)
        }
        ToolbarItem(placement: .confirmationAction) {
          ToolbarConfirmButton(title: "Save") {
            Task {
              if await model.save() { dismiss() }
            }
          }
          .disabled(!model.hasChanges || model.write.isSaving)
        }
      }
    }
    .interactiveDismissDisabled(model.write.isSaving)
    // At the accessibility sizes half the screen holds the quick choices and little more.
    .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    .presentationDragIndicator(.visible)
  }
}

#Preview {
  let session = Session.stub(transport: StubTransport(routes: [:]))
  Color.clear
    .sheet(isPresented: .constant(true)) {
      UnitPreferencesSheet()
    }
    .environment(session)
}
