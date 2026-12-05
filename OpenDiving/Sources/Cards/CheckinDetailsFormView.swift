import OpenDivingKit
import SwiftUI

/// The *Edit* of the profile's *Cards* → *Dive Center Check-in*: the details a dive shop's desk
/// asks for, laid out as a pushed record form is, with one save that closes it.
struct CheckinDetailsFormView: View {
  @Environment(Session.self) private var session

  var body: some View {
    CheckinForm(session: session)
      .navigationTitle("Edit Check-in Details")
      .navigationBarTitleDisplayMode(.inline)
      .followsAccount(session)
  }
}

private struct CheckinForm: View {
  @State private var model: CheckinDetailsModel

  @Environment(\.dismiss) private var dismiss

  init(session: Session) {
    _model = State(initialValue: CheckinDetailsModel(session: session))
  }

  var body: some View {
    Form {
      if model.details != nil {
        // The rows, the portrait's among them, are off while the form saves.
        Group {
          CheckinAboutSection(model: model)
          CheckinPoliciesSection(model: model)
          CheckinContactsSection(model: model)
        }
        .disabled(model.isSaving)
      } else if let failure = model.loadFailure, !model.isLoading {
        Section {
          VStack(alignment: .leading, spacing: 8) {
            FieldMessage("Your check-in details didn’t load. \(failure)")
            Button("Try again") { Task { await model.load() } }
              .needsServer()
              .accentRow()
              .buttonStyle(.borderless)
          }
        }
      } else {
        Section {
          HStack {
            BubbleSpinner()
            Text("Loading your check-in details…")
          }
          .foregroundStyle(.secondary)
        }
      }
    }
    .background(TapEndsTyping())
    .pinnedToBottom {
      if model.details != nil {
        FormSaveBar(
          label: model.isSaving ? "Saving…" : "Save changes", error: model.saveFailure
        ) {
          Task {
            if await model.save() { dismiss() }
          }
        }
        .disabled(model.isSaving)
        .needsServer()
      }
    }
    .navigationBarBackButtonHidden(model.isSaving)
    .task {
      await model.load()
      await model.followRoute()
    }
  }
}

#Preview {
  NavigationStack {
    CheckinDetailsFormView()
  }
  .environment(Session.stub(transport: StubTransport(routes: [:])))
}
