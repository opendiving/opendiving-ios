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
      UnitChoiceSections(units: model.units) { system in
        Task { await model.setUnits(system) }
      } choose: { family, system in
        Task { await model.setUnit(family, to: system) }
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

/// The tags, each renamed in its row or deleted after a confirmation, from its context menu or a
/// swipe.
private struct TagsSection: View {
  let model: TagsModel
  @Environment(Session.self) private var session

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
      }
    }
    // The list's own insets, which the row takes over.
    .padding(.horizontal, 16)
    .padding(.vertical, 15)
    // A swipe slides the row on the cell's own fill.
    .background(Color(.secondarySystemGroupedBackground))
    .contextMenu {
      Button("Rename", systemImage: "pencil") { rename(tag) }
        .actionEnabled(isEnabled)
      Button("Delete", systemImage: "trash", role: .destructive) { delete(tag) }
        .actionEnabled(isEnabled)
    }
    // The gear service list's swipe rather than the list's own, which draws its buttons apart
    // from the row.
    .rowSwipeActions(
      leading: canAct
        ? [
          RowSwipeAction(title: "Rename", image: Image(systemName: "pencil"), fill: .brandTeal) {
            rename(tag)
          }
        ] : [],
      trailing: canAct
        ? [
          RowSwipeAction(title: "Delete", image: Image(systemName: "trash"), fill: .dangerFill) {
            delete(tag)
          }
        ] : []
    )
    .rowConfirmation(
      TagsModel.deleteTitle, for: tag, confirming: Bindable(model).confirmingDelete
    ) { tag in
      Button("Delete", role: .destructive) { Task { await model.confirmDelete(tag) } }
    } message: { tag in
      Text(TagsModel.deleteMessage(tag))
    }
    // The row draws its own insets, so its fill reaches the cell's edges.
    .listRowInsets(EdgeInsets())
  }

  private var isEnabled: Bool { !model.isBusy && model.rename.editing == nil }

  /// A swipe, which has no disabled look, is offered only while its actions could run.
  private var canAct: Bool { isEnabled && session.hasRoute }

  private func rename(_ tag: TagRead) {
    model.rename.begin(tag.uuid, name: tag.name)
  }

  private func delete(_ tag: TagRead) {
    model.confirmingDelete = tag
  }
}

#Preview {
  NavigationStack {
    PreferencesScreen()
  }
  .environment(Session.stub(transport: StubTransport(routes: [:])))
}
