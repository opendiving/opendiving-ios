import OpenDivingKit
import SwiftUI

/// The portrait as the form's head, as *Account* has the profile picture, then *About You*: the
/// date of birth, the phone and the email the diver gives out.
struct CheckinAboutSection: View {
  @Bindable var model: CheckinDetailsModel

  var body: some View {
    Section {
      PictureHeader(model: model.portrait, save: .withForm)
        .disabled(model.isSaving)
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 5, trailing: 0))
    }
    .listRowBackground(Color.clear)
    CheckinGroupSection(model: model, group: .about) {
      VStack(alignment: .leading, spacing: 6) {
        CalendarDateField(label: "Date of birth", date: $model.draft.dateOfBirth)
        FieldMessage(model.problems[.dateOfBirth])
      }
      InlineTextField(
        title: "Phone number", placeholder: "", text: $model.draft.phone,
        error: model.problems[.phone], keyboard: .phonePad, contentType: .telephoneNumber)
      VStack(alignment: .leading, spacing: 6) {
        InlineTextField(
          title: "Email", placeholder: "", text: $model.draft.email, error: model.problems[.email],
          keyboard: .emailAddress, contentType: .emailAddress, verbatim: true)
        if let signIn = model.signInEmail, !model.draft.emailIs(signIn) {
          Button("Use my sign-in email") { model.draft.email = signIn }
            .accentRow()
            .buttonStyle(.borderless)
            .font(.footnote)
        }
      }
    }
  }
}

#Preview {
  let session = Session.stub(transport: StubTransport(routes: [:]))
  Form {
    CheckinAboutSection(model: CheckinDetailsModel(session: session))
  }
  .environment(session)
}
