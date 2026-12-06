import Foundation

/// The listings a contact picker or the contact form offers, and a picker's pick of one, which
/// makes the diver's contact at once: no form, and nothing matched against the contacts the
/// diver has, whatever their names.
@MainActor
public enum ContactListings {
  /// The shortest search the api finds listings for.
  public static let shortestSearch = 2

  /// The listings `text` finds, those near `near` first; none offline, for a search too short,
  /// or when the search fails, so nothing waits for a connection.
  public static func search(_ text: String, near: DeviceLocation? = nil, session: Session) async
    -> [ContactListing]
  {
    let search = text.trimmedOfWhitespace
    guard search.count >= shortestSearch, case .signedIn = session.state,
      session.connectivity.isRouteAvailable, let client = session.client
    else { return [] }
    let page = try? await client.lookupContactsAndListings(
      search: search, near: near, listingsOnly: true, page: 1, itemsPerPage: 1)
    return page?.listings ?? []
  }

  /// Queues `listing` as a new contact holding every member it carries, with `roles`, the
  /// host's, ticked beside its own, and returns the row the picker then holds.
  public static func add(_ listing: ContactListing, roles: [String], to outbox: OutboxModel)
    -> Result<FormPickerRow, ListingRefused>
  {
    var values = ContactFormValues(roles: roles)
    values.take(listing, keeping: roles)
    let body: ContactCreate
    do {
      body = try values.toCreate()
    } catch {
      let reason = error.issues.first?.message ?? "it holds something a contact cannot"
      return .failure(ListingRefused(sentence: "This listing could not be added: \(reason)."))
    }
    do {
      let item = try outbox.queue(.createContact(body))
      guard let ref = item.creates else {
        return .failure(ListingRefused(sentence: "This listing could not be added. Try again."))
      }
      return .success(FormPickerRow(ref: ref, title: body.name, subtitle: listing.subtitle))
    } catch {
      return .failure(
        ListingRefused(sentence: RecordSheetModel<ContactFormValues>.sentence(error)))
    }
  }
}

/// Why a listing picked could not be made a contact, in the sentence the picker shows.
public struct ListingRefused: Error, Hashable, Sendable {
  public let sentence: String
}
