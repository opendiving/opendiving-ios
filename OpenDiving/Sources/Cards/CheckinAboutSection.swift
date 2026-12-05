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
        .disabled(model.isSaving)
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 5, trailing: 0))
    }
    .listRowBackground(Color.clear)
    CheckinGroupSection(model: model, group: .about) {
      ForEach(CheckinAboutField.allCases, id: \.self) { field in
        row(field)
      }
    }
  }

  private func row(_ field: CheckinAboutField) -> some View {
    let value = field.shown(in: model.draft)
    return NavigationLink {
      CheckinFieldScreen(field: field, model: model)
    } label: {
      VStack(alignment: .leading, spacing: 6) {
        Label {
          // The label stands in while there is nothing to show, as a box's placeholder does.
          Text(value ?? field.label)
            .foregroundStyle(value == nil ? .secondary : .primary)
        } icon: {
          RowLabelIcon(icon: field.icon)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(field.label)
        .accessibilityValue(value ?? "Not set")
        FieldMessage(model.problems[field.field])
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
