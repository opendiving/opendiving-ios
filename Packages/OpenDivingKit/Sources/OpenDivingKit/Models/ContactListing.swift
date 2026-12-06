import Foundation

/// A listing: a dive centre, shop or club as OpenStreetMap publishes it, which
/// `GET /contacts/lookup` offers after the diver's own contacts. It is no record of anyone's,
/// so it has no uuid; its members are the ones a contact's create takes.
public struct ContactListing: Codable, Hashable, Sendable, Identifiable {
  public let name: String
  /// Role keys, in the vocabulary's order.
  public let roles: [String]
  public let phone: String?
  public let email: String?
  /// The business's website, at most one.
  public let links: [WebLink]
  /// Present only with a country.
  public let address: ContactAddressRead?
  public let latitude: Double
  public let longitude: Double
  /// The business's entry in OpenStreetMap.
  public let externalIds: [ExternalIdRead]
  /// The credit owed wherever the listing is shown, a markdown link.
  public let attribution: String

  public init(
    name: String, roles: [String] = [], phone: String? = nil, email: String? = nil,
    links: [WebLink] = [], address: ContactAddressRead? = nil, latitude: Double,
    longitude: Double, externalIds: [ExternalIdRead] = [], attribution: String
  ) {
    self.name = name
    self.roles = roles
    self.phone = phone
    self.email = email
    self.links = links
    self.address = address
    self.latitude = latitude
    self.longitude = longitude
    self.externalIds = externalIds
    self.attribution = attribution
  }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    name = try c.decode(String.self, forKey: .name)
    roles = try c.decodeIfPresent([String].self, forKey: .roles) ?? []
    phone = try c.decodeIfPresent(String.self, forKey: .phone)
    email = try c.decodeIfPresent(String.self, forKey: .email)
    links = try c.decodeLinks(forKey: .links)
    address = try c.decodeIfPresent(ContactAddressRead.self, forKey: .address)
    latitude = try c.decode(Double.self, forKey: .latitude)
    longitude = try c.decode(Double.self, forKey: .longitude)
    // An api that does not yet keep a contact's entries sends none.
    externalIds = try c.decodeIfPresent([ExternalIdRead].self, forKey: .externalIds) ?? []
    attribution = try c.decode(String.self, forKey: .attribution)
  }

  /// The OpenStreetMap entry where there is one, else the name at its point.
  public var id: String {
    externalIds.first.map { "\($0.registry):\($0.identifier)" }
      ?? "\(name)@\(latitude),\(longitude)"
  }

  /// The town and the country, which tell two listings of one name apart.
  public var subtitle: String? { address?.townAndCountry }

  /// The mark a picker row carries to say it is a listing and not one of the diver's contacts.
  public static let mark = "Listing"
}

/// `GET /contacts/lookup`'s page: the diver's contacts, and after them the listings the search
/// finds, which are not paged.
public struct ContactLookupPage: Codable, Sendable {
  public let data: [ContactLookupItem]
  public let totalCount: Int
  public let hasMore: Bool
  public let page: Int
  public let itemsPerPage: Int
  /// Empty unless the search found some where the diver's rows end; an api that offers none
  /// sends no member, which reads as empty too.
  public let listings: [ContactListing]

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    data = try c.decode([ContactLookupItem].self, forKey: .data)
    totalCount = try c.decode(Int.self, forKey: .totalCount)
    hasMore = try c.decode(Bool.self, forKey: .hasMore)
    page = try c.decode(Int.self, forKey: .page)
    itemsPerPage = try c.decode(Int.self, forKey: .itemsPerPage)
    listings = try c.decodeIfPresent([ContactListing].self, forKey: .listings) ?? []
  }
}

extension ContactLookupPage: Equatable {}
