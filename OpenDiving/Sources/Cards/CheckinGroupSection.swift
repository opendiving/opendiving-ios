import OpenDivingKit
import SwiftUI

/// One group of the check-in details: its title over its fields and its line under them, the
/// fields off while the form saves.
struct CheckinGroupSection<Fields: View>: View {
  let model: CheckinDetailsModel
  let group: CheckinGroup
  @ViewBuilder let fields: Fields

  var body: some View {
    Section {
      fields
        .disabled(model.isSaving)
    } header: {
      Text(group.title)
    } footer: {
      Text(group.description)
    }
  }
}

#Preview {
  let session = Session.stub(transport: StubTransport(routes: [:]))
  Form {
    CheckinGroupSection(model: CheckinDetailsModel(session: session), group: .about) {
      Text("Fields")
    }
  }
  .environment(session)
}
