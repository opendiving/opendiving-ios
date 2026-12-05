import OpenDivingKit
import SwiftUI

/// One of *About You*'s details on a screen of its own, as *Account* edits the name: the field,
/// why the last save refused it, and *Done*, which puts it in the form for the form's own save.
/// Back leaves the form as it was.
struct CheckinFieldScreen: View {
  let field: CheckinAboutField
  let model: CheckinDetailsModel

  @State private var text: String
  @State private var day: Date
  @FocusState private var focused: Bool
  @Environment(\.dismiss) private var dismiss

  init(field: CheckinAboutField, model: CheckinDetailsModel) {
    self.field = field
    self.model = model
    _text = State(initialValue: field == .phone ? model.draft.phone : model.draft.email)
    _day = State(
      initialValue: model.draft.dateOfBirth.flatMap(CalendarDateField.instant) ?? Date())
  }

  var body: some View {
    Form {
      Section {
        if field == .dateOfBirth {
          DatePicker(field.label, selection: $day, in: ...Date(), displayedComponents: .date)
            .datePickerStyle(.wheel)
            .labelsHidden()
            .frame(maxWidth: .infinity)
        } else {
          TextField(field.label, text: $text)
            .keyboardType(field == .phone ? .phonePad : .emailAddress)
            .textContentType(field == .phone ? .telephoneNumber : .emailAddress)
            .textInputAutocapitalization(field == .email ? .never : nil)
            .autocorrectionDisabled(field == .email)
            .submitLabel(.done)
            .focused($focused)
            .onSubmit(done)
        }
      } footer: {
        FieldMessage(model.problems[field.field])
      }
      if field == .email, let signIn = model.signInEmail,
        !CheckinDetailsDraft.email(text, is: signIn)
      {
        Section {
          Button("Use my sign-in email") { text = signIn }
            .accentRow()
        }
      }
      if field == .dateOfBirth, model.draft.dateOfBirth != nil {
        Section {
          Button("Remove date of birth") {
            model.draft.dateOfBirth = nil
            dismiss()
          }
          .dangerRow()
        }
      }
    }
    .navigationTitle(field.label)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        ToolbarConfirmButton(title: "Done", action: done)
      }
    }
    .onAppear { focused = field != .dateOfBirth }
  }

  private func done() {
    switch field {
    case .dateOfBirth: model.draft.dateOfBirth = CalendarDateField.calendarDate(day)
    case .phone: model.draft.phone = text
    case .email: model.draft.email = text
    }
    dismiss()
  }
}

#Preview {
  let session = Session.stub(transport: StubTransport(routes: [:]))
  NavigationStack {
    CheckinFieldScreen(field: .email, model: CheckinDetailsModel(session: session))
  }
  .environment(session)
}
