import OpenDivingKit
import SwiftUI

/// The portrait as the form's head, as *Account* has the profile picture, then *About You*: the
/// date of birth, the phone and the email the diver gives out, each its value beside its symbol
/// and a screen of its own, as *Account*'s name is.
struct CheckinAboutSection: View {
  @Bindable var model: CheckinDetailsModel

  var body: some View {
    Section {
      PictureHeader(model: model.portrait, save: .withForm)
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 5, trailing: 0))
    }
    .listRowBackground(Color.clear)
    Section(CheckinGroup.about.title) {
      ForEach(CheckinAboutField.allCases, id: \.self) { field in
        NavigationLink {
          CheckinFieldScreen(field: field, model: model)
        } label: {
          VStack(alignment: .leading, spacing: 6) {
            FieldRowLabel(label: field.label, value: field.shown(in: model.draft), icon: field.icon)
            FieldMessage(model.problems[field.field])
          }
        }
      }
    }
  }
}

#Preview {
  let session = Session.stub(transport: StubTransport(routes: [:]))
  NavigationStack {
    Form {
      CheckinAboutSection(model: CheckinDetailsModel(session: session))
    }
  }
  .environment(session)
}
