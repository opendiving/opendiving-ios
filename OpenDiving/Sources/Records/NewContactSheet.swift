import OpenDivingKit
import SwiftUI

/// The web's *New Contact* dialog, opened from a dive's dive-centre picker with that role
/// ticked: queues the contact and hands back its ref, or reopens a queued create the server
/// refused (`failedItem`) and queues it again.
struct NewContactSheet: View {
  let failedItem: UUID?
  let onCreated: (RecordRef) -> Void
  var roles = ContactFormValues.diveCenterRoles

  @Environment(Session.self) private var session

  init(failedItem: UUID? = nil, onCreated: @escaping (RecordRef) -> Void) {
    self.failedItem = failedItem
    self.onCreated = onCreated
  }

  /// Opens with other roles ticked: a course's school, a trip part's place to stay.
  init(roles: [String], onCreated: @escaping (RecordRef) -> Void) {
    self.init(onCreated: onCreated)
    self.roles = roles
  }

  var body: some View {
    ContactSheetForm(
      model: RecordSheetModel(
        outbox: OutboxModel(session: session), values: ContactFormValues(roles: roles),
        failedItem: failedItem),
      map: MapStyleModel(session: session), hostRoles: failedItem == nil ? roles : [],
      onCreated: onCreated)
  }
}

/// The contact form, in the web's dialog's sheet or pushed as a screen of its own, which a
/// contact has in place of a page and so offers its delete too. Its name field offers listings,
/// online, and a pick puts what the listing holds into the form over what was there.
struct ContactSheetForm: View {
  @State var model: RecordSheetModel<ContactFormValues>
  @State var map: MapStyleModel
  var isPushed = false
  /// The roles the host opened the form with, which stay ticked beside a listing's.
  var hostRoles: [String] = []
  let onCreated: (RecordRef) -> Void
  var onDeleted: () -> Void = {}

  @Environment(Session.self) private var session
  @State private var mapOpen = false
  @State private var listings: [ContactListing] = []
  /// The name the form opened on, or the last listing picked, which offers nothing: only what
  /// the diver types is searched.
  @State private var quietName: String?

  var body: some View {
    RecordSheetForm(
      title: model.isEditing ? "Edit Contact" : "New Contact", isReopened: model.isReopened,
      isChanged: model.isChanged, createLabel: "Create contact", isPushed: isPushed,
      note: model.note,
      saveError: model.saveError, deletion: deletion, save: save
    ) {
      Section {
        TextBox(
          label: "Name *", placeholder: "e.g. Blue Ocean Dive Center", text: $model.values.name,
          message: model.message("name"))
      }
      if !listings.isEmpty {
        ListingRows(listings: listings, take: take)
      }
      Section("Roles") {
        ForEach(FormVocabulary.contactRoles, id: \.self) { role in
          Toggle(RecordSheetText.contactRole(role), isOn: ticked(role))
            .tint(.brandTeal)
        }
      }
      Section {
        TextBox(
          label: "Phone", text: $model.values.phone, message: model.message("phone"),
          keyboard: .phonePad)
        TextBox(
          label: "Email", text: $model.values.email, message: model.message("email"),
          keyboard: .emailAddress, verbatim: true)
      }
      RecordLinksField(links: $model.values.links) { model.message("links", index: $0, member: $1) }
      Section {
        TextBox(
          label: "Address", placeholder: "Street, number, building, unit",
          text: $model.values.street, message: model.message("address", member: "street"))
        TextBox(
          label: "City", text: $model.values.city,
          message: model.message("address", member: "city"))
        TextBox(
          label: "Postcode", text: $model.values.postcode,
          message: model.message("address", member: "postcode"))
        TextBox(
          label: "Region", text: $model.values.region,
          message: model.message("address", member: "region"))
        TextBox(
          label: model.values.hasAddress ? "Country *" : "Country", text: $model.values.country,
          message: model.message("address", member: "country"))
      }
      Section {
        CoordinateFields(
          latitude: $model.values.latitude, longitude: $model.values.longitude,
          latitudeMessage: model.message("latitude"),
          longitudeMessage: model.message("longitude"),
          hint: CoordinateHint.contact(hasMap: map.hasMap))
        if let style = map.shown {
          if mapOpen {
            PinMap(
              style: style, name: "the contact", latitude: model.values.latitude,
              longitude: model.values.longitude
            ) { latitude, longitude in
              model.values.latitude = latitude
              model.values.longitude = longitude
            }
          } else {
            Button {
              mapOpen = true
            } label: {
              Label("Show map", icon: .mapPin)
            }
            .accentRow()
          }
        }
      }
      RegistriesSection(entries: $model.values.externalIds)
      Section {
        NotesField(
          placeholder: "Opening hours, who to ask for, what to bring...", text: $model.values.notes,
          error: model.message("notes"))
      }
    }
    .showsMapStyle(map)
    .task(id: model.values.name) {
      let name = model.values.name
      if quietName == nil { quietName = name }
      guard name != quietName else {
        listings = []
        return
      }
      try? await Task.sleep(for: .milliseconds(300))
      guard !Task.isCancelled else { return }
      listings = await ContactListings.search(name, session: session)
    }
  }

  private func take(_ listing: ContactListing) {
    model.values.take(listing, keeping: hostRoles)
    quietName = model.values.name
    listings = []
  }

  private func ticked(_ role: String) -> Binding<Bool> {
    Binding(
      get: { model.values.roles.contains(role) }, set: { model.values.setRole(role, $0) })
  }

  private var deletion: RecordDeletion? {
    guard model.canDelete else { return nil }
    return RecordDeletion(
      title: "Delete contact", message: RecordDeletionText.contact, delete: model.delete,
      onDeleted: onDeleted)
  }

  private func save() -> Bool {
    guard let ref = model.save() else { return false }
    onCreated(ref)
    return true
  }
}

#Preview {
  NewContactSheet { _ in }
    .environment(Session.stub(transport: StubTransport(routes: [:])))
}
