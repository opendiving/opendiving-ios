import Foundation
import Synchronization
import Testing

@testable import OpenDivingKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// A listing from OpenStreetMap: put into the contact form over what it held, or picked in a
/// contact picker and made the diver's contact at once.
@MainActor
struct ContactListingsTests {
  static let entry = ExternalIdRead(registry: "openstreetmap", identifier: "node/33755515")

  static let listing = ContactListing(
    name: "Example Divers Dahab", roles: ["school", "dive_center"], phone: "+20 69 000 0001",
    links: [WebLink(url: "https://divers.example.org")],
    address: ContactAddressRead(street: "Mashraba Street 4", city: "Dahab", country: "Egypt"),
    latitude: 28.4931, longitude: 34.5184, externalIds: [entry],
    attribution: "[Data © OpenStreetMap contributors, ODbL 1.0.](https://osm.org/copyright)")

  nonisolated static let page = """
    {"data":[],"total_count":0,"has_more":false,"page":1,"items_per_page":1,"listings":[
      {"name":"Example Divers Dahab","roles":["dive_center"],"latitude":28.4931,
       "longitude":34.5184,"external_ids":[{"registry":"openstreetmap","identifier":"node/1"}],
       "attribution":"[Data © OpenStreetMap contributors, ODbL 1.0.](https://osm.org/copyright)"}
    ]}
    """

  // MARK: - The form

  @Test func aPickReplacesWhatTheListingHoldsAndLeavesTheRest() {
    var values = ContactFormValues(
      name: "Blue Ocean", roles: ["other"], phone: "+20 1", email: "me@example.org",
      links: [WebLinkRow(url: "blueocean.example")], street: "Old Road", city: "Hurghada",
      postcode: "84511", region: "Red Sea", country: "Egypt", latitude: "27.2",
      longitude: "33.8", notes: "Ask for Sam.")
    values.take(Self.listing)
    #expect(values.name == "Example Divers Dahab")
    #expect(values.roles == ["dive_center", "school"])
    #expect(values.phone == "+20 69 000 0001")
    // The listing holds no email: the diver's stays.
    #expect(values.email == "me@example.org")
    #expect(values.links == [WebLinkRow(url: "https://divers.example.org")])
    // The address is one member: the parts the listing lacks are emptied with the rest.
    #expect(values.street == "Mashraba Street 4")
    #expect(values.city == "Dahab")
    #expect(values.postcode == "")
    #expect(values.region == "")
    #expect(values.country == "Egypt")
    #expect(values.latitude == "28.4931" && values.longitude == "34.5184")
    #expect(
      values.externalIds == [
        ExternalIdWrite(registry: "openstreetmap", identifier: "node/33755515")
      ])
    #expect(values.notes == "Ask for Sam.")
  }

  @Test func theHostsRolesStayTickedBesideTheListings() {
    var values = ContactFormValues(roles: ["accommodation"])
    values.take(Self.listing, keeping: ["accommodation"])
    #expect(values.roles == ["dive_center", "school", "accommodation"])
  }

  @Test func anEditSendsTheEntriesOnlyWhenTheyChanged() throws {
    let contact = try KitFixture.decode(ContactRead.self, "contact")
    #expect(contact.externalIds == [Self.entry])
    let opened = ContactFormValues(editing: contact)
    var edited = opened
    edited.notes = "Nitrox."
    #expect(try edited.diff(from: opened).externalIds == nil)
    edited.externalIds = []
    let update = try edited.diff(from: opened)
    #expect(update.externalIds == [])
    #expect(opened.applying(update).externalIds.isEmpty)
  }

  @Test func aCreateSendsEntriesOnlyWhenItHoldsOne() throws {
    #expect(try ContactFormValues(name: "Typed").toCreate().externalIds == nil)
    var values = ContactFormValues()
    values.take(Self.listing)
    let body = try values.toCreate()
    #expect(body.externalIds?.map(\.identifier) == ["node/33755515"])
    // A refused create reopens with its entry.
    #expect(ContactFormValues(reopening: .createContact(body))?.externalIds == values.externalIds)
  }

  @Test func aContactFromAnApiWithoutEntriesHasNone() throws {
    let page = try KitFixture.decode(PaginatedListResponse<ContactRead>.self, "contacts-page")
    #expect(page.data.allSatisfy { $0.externalIds.isEmpty })
  }

  // MARK: - The lookup

  @Test func theLookupDecodesItsListingsAndAnOlderApiOffersNone() throws {
    let page = try KitFixture.roundTrip(ContactLookupPage.self, "lookup-contacts")
    #expect(page.data.count == 2)
    let listing = try #require(page.listings.first)
    #expect(listing.name == "Example Divers Dahab")
    #expect(listing.subtitle == "Dahab, Egypt")
    #expect(listing.externalIds.map(\.identifier) == ["node/33755515"])
    #expect(listing.attribution.contains("osm.org/copyright"))

    let older = try APICoding.decoder().decode(
      ContactLookupPage.self,
      from: Data(#"{"data":[],"total_count":0,"has_more":false,"page":1,"items_per_page":50}"#.utf8)
    )
    #expect(older.listings.isEmpty)
  }

  // MARK: - A picker's pick

  @Test func aPickQueuesANewContactWithEveryMemberAndTheHostsRole() async throws {
    let world = try FormWorld()
    try await world.loaded()
    world.offline()
    let model = await world.form(.create)
    let row = try model.add(Self.listing).get()
    #expect(row.isPending)
    #expect(row.title == "Example Divers Dahab")
    #expect(row.subtitle == "Dahab, Egypt")
    #expect(model.row(row.ref, .contact).title == "Example Divers Dahab")
    let create = try #require(
      model.outbox.items.compactMap { item -> ContactCreate? in
        if case .createContact(let body) = item.operation { body } else { nil }
      }.first)
    #expect(create.roles == ["dive_center", "school"])
    #expect(create.phone == "+20 69 000 0001")
    #expect(create.email == nil)
    #expect(create.links == [WebLink(url: "https://divers.example.org")])
    #expect(create.address?.city == "Dahab")
    #expect(create.latitude == 28.4931 && create.longitude == 34.5184)
    #expect(
      create.externalIds == [
        ExternalIdWrite(registry: "openstreetmap", identifier: "node/33755515")
      ])
    #expect(create.notes == "")
  }

  @Test func aPickOfANameTheDiverHasMakesASecondContact() async throws {
    let world = try FormWorld()
    try await world.loaded()
    world.offline()
    let model = await world.form(.create)
    let first = try model.add(Self.listing).get()
    let second = try ContactListings.add(Self.listing, roles: ["shop"], to: model.outbox).get()
    #expect(first.ref != second.ref)
    #expect(model.outbox.items.count == 2)
  }

  @Test func aListingAContactCannotHoldIsRefusedWithItsReason() async throws {
    let world = try FormWorld()
    try await world.loaded()
    world.offline()
    let model = await world.form(.create)
    let long = ContactListing(
      name: String(repeating: "a", count: 300), latitude: 1, longitude: 2,
      attribution: Self.listing.attribution)
    guard case .failure(let refused) = model.add(long) else {
      Issue.record("a name over the limit was queued")
      return
    }
    #expect(refused.sentence.hasPrefix("This listing could not be added: "))
    #expect(model.outbox.items.isEmpty)
  }

  // MARK: - Searching

  @Test func offlineNoListingIsAskedFor() async throws {
    let world = try FormWorld()
    try await world.loaded()
    world.offline()
    let mark = world.server.mark
    #expect(await ContactListings.search("Example", session: world.session).isEmpty)
    let model = await world.form(.create)
    #expect(await model.search(.contact, matching: "Example").listings.isEmpty)
    #expect(!world.server.sent.dropFirst(mark).contains { $0.route == "GET contacts/lookup" })
  }

  @Test func aSearchTooShortIsNotSent() async throws {
    let world = try FormWorld()
    try await world.loaded()
    let mark = world.server.mark
    #expect(await ContactListings.search(" E ", session: world.session).isEmpty)
    #expect(!world.server.sent.dropFirst(mark).contains { $0.route == "GET contacts/lookup" })
  }

  @Test func theFormsSearchAsksForListingsAlone() async throws {
    let world = try FormWorld()
    try await world.loaded()
    let asked = Mutex<[URLQueryItem]>([])
    world.server.override { request, _ in
      guard request.route == "GET contacts/lookup" else { return nil }
      let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems
      asked.withLock { $0 = items ?? [] }
      return .json(Self.page)
    }
    let found = await ContactListings.search("Example", session: world.session)
    #expect(found.map(\.name) == ["Example Divers Dahab"])
    let query = asked.withLock { $0 }
    #expect(query.contains(URLQueryItem(name: "listings_only", value: "true")))
    #expect(query.contains(URLQueryItem(name: "search", value: "Example")))
  }

  @Test func theDiveCentrePickerOffersListingsNearTheFirstSite() async throws {
    let world = try FormWorld()
    try await world.loaded()
    let asked = Mutex<[URLQueryItem]>([])
    world.server.override { request, _ in
      guard request.route == "GET contacts/lookup" else { return nil }
      let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems
      asked.withLock { $0 = items ?? [] }
      return .json(Self.page)
    }
    let model = await world.form(.create)
    let site = DiveSiteLookupItem(
      ref: .server(UUID()), name: "Lighthouse", latitude: 28.5, longitude: 34.52)
    model.take(site)
    model.addSite(site.ref)
    let found = await model.search(.contact, matching: "Example")
    #expect(found.listings.map(\.name) == ["Example Divers Dahab"])
    let query = asked.withLock { $0 }
    #expect(query.contains(URLQueryItem(name: "latitude", value: "28.5")))
    #expect(query.contains(URLQueryItem(name: "longitude", value: "34.52")))
    #expect(!query.contains { $0.name == "listings_only" })
  }
}
