import OpenDivingKit
import SwiftUI

/// *Settings* → *Preferences*: the account's units, saved on change, and its tags.
struct PreferencesScreen: View {
  @Environment(Session.self) private var session

  var body: some View {
    PreferencesList(session: session)
      .navigationTitle("Preferences")
      .followsAccount(session)
  }
}

private struct PreferencesList: View {
  @State private var model: PreferencesModel

  init(session: Session) {
    _model = State(initialValue: PreferencesModel(session: session))
  }

  var body: some View {
    List {
      Section {
        ForEach(UnitSystem.allCases, id: \.self) { system in
          QuickChoiceRow(system: system, isChosen: model.units.shared == system) {
            Task { await model.setUnits(system) }
          }
        }
        if model.units.shared == nil {
          ChoiceRow(isChosen: true) {
            Text(UnitsText.custom)
          }
        }
      } header: {
        Text("Units")
      }
      .disabled(model.write.isSaving)
      .needsServer()
      Section {
        ForEach(UnitFamily.allCases, id: \.self) { family in
          Picker(
            UnitsText.label(family),
            selection: Binding(
              get: { model.units[family] },
              set: { system in Task { await model.setUnit(family, to: system) } })
          ) {
            ForEach(UnitSystem.allCases, id: \.self) { system in
              Text(UnitsText.label(system, of: family)).tag(system)
            }
          }
          .pickerStyle(.menu)
          .tint(Color.accentText)
        }
      } header: {
        Text("Each measurement")
      } footer: {
        VStack(alignment: .leading, spacing: 8) {
          if let failure = model.write.failure {
            FieldMessage(failure)
          }
          Text(UnitsText.description)
          Text(UnitsText.storedDescription)
          Text(UnitsText.entryDescription)
        }
      }
      .disabled(model.write.isSaving)
      .needsServer()
      TagsSection(model: model.tags)
    }
  }
}

/// A quick choice: its name, the units it sets, and a check while every family is in it.
private struct QuickChoiceRow: View {
  let system: UnitSystem
  let isChosen: Bool
  let choose: () -> Void

  var body: some View {
    Button(action: choose) {
      ChoiceRow(isChosen: isChosen) {
        VStack(alignment: .leading, spacing: 2) {
          Text(UnitsText.label(system))
          Text(UnitsText.summary(system))
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
      }
    }
  }
}

/// A row of a single choice, checked while it is the one that holds.
private struct ChoiceRow<Content: View>: View {
  let isChosen: Bool
  @ViewBuilder let content: Content

  var body: some View {
    HStack {
      content.foregroundStyle(Color.primary)
      Spacer()
      if isChosen {
        Image(systemName: "checkmark")
          .foregroundStyle(Color.accentText)
          .accessibilityHidden(true)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(isChosen ? .isSelected : [])
  }
}

/// The tags, each renamed in its row or deleted after a confirmation.
private struct TagsSection: View {
  let model: TagsModel

  var body: some View {
    Section {
      if let tags = model.tags {
        if let lastUpdated = model.lastUpdated {
          LastUpdatedLine(date: lastUpdated)
        }
        if tags.isEmpty {
          Text("No tags yet. Add one to a dive or a dive site from its form.")
            .foregroundStyle(.secondary)
        }
        ForEach(tags) { tag in
          if model.rename.editing == tag.uuid {
            InlineRenameRow(
              original: tag.name, draft: Bindable(model.rename).draft,
              canSave: model.rename.canSave,
              isSaving: model.rename.isSaving
            ) {
              Task { await model.saveRename() }
            } stop: {
              model.rename.stop()
            }
          } else {
            row(tag)
          }
        }
      } else if let failure = model.loadFailure {
        Text("Your tags could not be loaded. " + failure)
          .foregroundStyle(.secondary)
      } else {
        HStack {
          BubbleSpinner()
          Text("Loading tags…")
        }
        .foregroundStyle(.secondary)
      }
    } header: {
      Text("Tags")
    } footer: {
      VStack(alignment: .leading, spacing: 8) {
        if let failure = model.rename.failure ?? model.deleteFailure {
          FieldMessage(failure)
        }
        Text(
          "The words you file dives and dive sites under. A rename reaches everything carrying"
            + " the tag.")
      }
    }
    .task { await model.load() }
    .task { await model.followRoute() }
  }

  private func row(_ tag: TagRead) -> some View {
    HStack(spacing: 12) {
      Text("\(tag.name) \(Text("· " + TagsModel.usage(tag)).foregroundStyle(.secondary))")
        .frame(maxWidth: .infinity, alignment: .leading)
      if model.deleting == tag.uuid {
        BubbleSpinner()
      } else {
        Button {
          model.rename.begin(tag.uuid, name: tag.name)
        } label: {
          Image(systemName: "pencil")
        }
        .accentRow()
        .accessibilityLabel("Rename \u{201C}\(tag.name)\u{201D}")
        Button(role: .destructive) {
          model.confirmingDelete = tag
        } label: {
          Image(systemName: "trash").dangerRow()
        }
        .accessibilityLabel("Delete \u{201C}\(tag.name)\u{201D}")
        .rowConfirmation(
          TagsModel.deleteTitle, for: tag, confirming: Bindable(model).confirmingDelete
        ) { tag in
          Button("Delete", role: .destructive) { Task { await model.confirmDelete(tag) } }
        } message: { tag in
          Text(TagsModel.deleteMessage(tag))
        }
      }
    }
    .buttonStyle(.borderless)
    .disabled(model.isBusy || model.rename.editing != nil)
    .needsServer()
  }
}

#Preview {
  NavigationStack {
    PreferencesScreen()
  }
  .environment(Session.stub(transport: StubTransport(routes: [:])))
}
