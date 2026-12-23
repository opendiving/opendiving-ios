import OpenDivingKit
import SwiftUI

/// The web's *New Gear* dialog, a cylinder's volume, working pressure and material shown only
/// for a cylinder: queues the item and hands back its ref, or reopens a queued create the
/// server refused (`failedItem`) and queues it again.
struct NewGearItemSheet: View {
  let failedItem: UUID?
  let onCreated: (RecordRef) -> Void
  /// A tank's cylinder picker opens it as a cylinder.
  var type: String?

  @Environment(Session.self) private var session

  init(failedItem: UUID? = nil, onCreated: @escaping (RecordRef) -> Void) {
    self.failedItem = failedItem
    self.onCreated = onCreated
  }

  /// Opens on a type, the way a picker for one kind of gear asks for a new one.
  init(type: String?, onCreated: @escaping (RecordRef) -> Void) {
    self.init(onCreated: onCreated)
    self.type = type
  }

  var body: some View {
    GearItemSheetForm(
      model: RecordSheetModel(
        outbox: OutboxModel(session: session), values: GearItemFormValues(type: type),
        failedItem: failedItem),
      lookups: LookupsModel(session: session), units: RecordEntryUnits(session: session),
      onCreated: onCreated)
  }
}

/// The gear item form, in a sheet or pushed as a screen of its own.
struct GearItemSheetForm: View {
  @State var model: RecordSheetModel<GearItemFormValues>
  @State var lookups: LookupsModel
  @State var units: RecordEntryUnits
  var isPushed = false
  /// The gear being edited, as last read.
  var item: GearItemRead?
  let onCreated: (RecordRef) -> Void
  var onDeleted: () -> Void = {}

  var body: some View {
    RecordSheetForm(
      title: model.isEditing ? "Edit Gear" : "New Gear", isReopened: model.isReopened,
      isChanged: model.isChanged, createLabel: "Create gear", isPushed: isPushed, note: model.note,
      saveError: model.saveError, deletion: deletion, save: save
    ) {
      Section {
        TextBox(
          label: "Name *", placeholder: "e.g. MK25 EVO", text: $model.values.name,
          message: model.message("name"))
        TextBox(
          label: "Brand", placeholder: "e.g. Scubapro", text: $model.values.brand,
          message: model.message("brand"))
        Picker("Type", selection: type) {
          Text("No type").tag(String?.none)
          ForEach(
            FormVocabulary.gearTypeGroups(including: model.values.type), id: \.self
          ) { group in
            Section {
              ForEach(group.types, id: \.self) { type in
                Text(VocabularyLabels.gearType(type) ?? type).tag(Optional(type))
              }
            } header: {
              if let title = group.title {
                Text(title)
              }
            }
          }
        }
      }
      if model.values.isCylinder {
        Section {
          HStack {
            DecimalBox(
              label: "Volume", key: "volume", placeholder: "e.g. 11.1", unit: "L",
              value: $model.values.volume, unreadable: $model.unreadable,
              message: model.message("volume"))
            VolumePresetsMenu(
              groups: VolumePresets.groups(
                for: units.account.volume, recent: lookups.recentVolumes),
              units: units.account.volume
            ) { model.values.pickVolume($0) }
          }
          RecordMeasuredField(
            label: "Working pressure", key: "working_pressure", measure: .pressure,
            units: units.units(.pressure), example: 232, value: $model.values.workingPressure,
            unreadable: $model.unreadable, message: model.message("working_pressure"),
            onToggle: { units.toggle(.pressure) })
          Picker("Material", selection: $model.values.material) {
            Text("Not recorded").tag(String?.none)
            ForEach(
              FormVocabulary.offered(
                FormVocabulary.cylinderMaterials, including: model.values.material),
              id: \.self
            ) { material in
              Text(RecordSheetText.cylinderMaterial(material)).tag(Optional(material))
            }
          }
        }
      }
      Section {
        Toggle("Rented, not owned", isOn: $model.values.rented)
          .tint(.brandTeal)
        NotesField(
          placeholder: "Serial number, service dates, sizing...", text: $model.values.notes,
          error: model.message("notes"))
      }
      RecordLinksField(links: $model.values.links) { model.message("links", index: $0, member: $1) }
    }
  }

  /// A type other than cylinder takes the cylinder's boxes away, and what they held with them.
  private var type: Binding<String?> {
    Binding(
      get: { model.values.type },
      set: { type in
        model.values.setType(type)
        if !model.values.isCylinder { model.unreadable.subtract(["volume", "working_pressure"]) }
      })
  }

  private var deletion: RecordDeletion? {
    guard model.canDelete else { return nil }
    let alternative = item.flatMap { item in
      GearItemDetailModel.offersArchiveInstead(item)
        ? RecordDeletion.Alternative(title: "Archive instead") {
          model.queue(GearItemDetailModel.archiveToggle(item))
        } : nil
    }
    return RecordDeletion(
      title: "Delete gear", message: RecordDeletionText.gearItem, alternative: alternative,
      delete: model.delete, onDeleted: onDeleted)
  }

  private func save() -> Bool {
    guard let ref = model.save() else { return false }
    onCreated(ref)
    return true
  }
}

#Preview {
  NewGearItemSheet(type: "cylinder") { _ in }
    .environment(Session.stub(transport: StubTransport(routes: [:])))
}
