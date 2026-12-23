import Foundation

/// The pickers of the dive form that list the diver's records.
public enum FormPicker: Hashable, Sendable {
  case course
  case trip
  /// The dive centre.
  case contact
  case diveSites
  case people
  case gear
  /// A tank's cylinder, among the gear.
  case cylinder

  /// What a picker says when it offers nothing, the web's sentences: the diver has no record of
  /// the kind, or has some and none of them is on offer.
  public func emptySentence(hasRecords: Bool) -> String {
    switch self {
    case .course: hasRecords ? "No courses match." : "No courses yet."
    case .trip: hasRecords ? "No trips match." : "No trips yet."
    case .contact: hasRecords ? "No contacts match." : "No contacts yet."
    case .diveSites: hasRecords ? "No dive sites match." : "No dive sites yet."
    case .people: hasRecords ? "Nobody matches." : "No people yet."
    case .gear: hasRecords ? "No gear matches." : "No gear yet."
    case .cylinder: hasRecords ? "No cylinders match." : "No cylinders in your gear yet."
    }
  }

  /// What a picked record is called while the phone has no name for it, the web's own.
  public var unnamed: String {
    switch self {
    case .course: "Course..."
    case .trip: "Trip..."
    case .contact: "Dive center..."
    case .diveSites: "Dive site..."
    case .people: "Person..."
    case .gear, .cylinder: "Gear item..."
    }
  }
}

/// One row a picker offers or shows picked: a record of the diver's, the server's or one the
/// phone has created and not yet sent, which the row marks as pending.
public struct FormPickerRow: Hashable, Sendable, Identifiable {
  public var id: RecordRef { ref }
  public let ref: RecordRef
  public let title: String
  /// What tells two of one name apart, or a cylinder's capacity.
  public let subtitle: String?
  public let isCommons: Bool
  /// What a Commons record's source asks to be shown wherever it is listed.
  public let attribution: String?

  public init(
    ref: RecordRef, title: String, subtitle: String? = nil, isCommons: Bool = false,
    attribution: String? = nil
  ) {
    self.ref = ref
    self.title = title
    self.subtitle = subtitle
    self.isCommons = isCommons
    self.attribution = attribution
  }

  /// Created on the phone and not yet on the server.
  public var isPending: Bool { ref.isLocal }

  public init(_ row: some LookupRow) {
    self.init(ref: row.ref, title: row.title, subtitle: row.subtitle)
  }

  public init(_ site: DiveSiteLookupItem) {
    self.init(
      ref: site.ref, title: site.title, subtitle: site.subtitle, isCommons: site.isCommons,
      attribution: site.attribution)
  }

  init(gear item: GearItemInfo) {
    self.init(
      ref: item.ref, title: DiveDetailText.gearItemLabel(name: item.name, brand: item.brand),
      subtitle: item.volume.map { "\(NumberText.plain($0)) L" })
  }
}

/// A species the aquatic-life picker offers: one the diver has logged, from the life list the
/// phone keeps, or a match the server's search found, which may still need resolving into the
/// catalogue before a dive can name it.
public struct SpeciesPick: Hashable, Sendable, Identifiable {
  public var id: String { uuid?.uuidString ?? "aphia:\(aphiaID ?? 0)" }
  /// The catalogue's species; nil for a register hit the server resolves on pick.
  public let uuid: UUID?
  public let aphiaID: Int?
  public let title: String
  public let subtitle: String?
  /// What the source's licence asks to be shown beside the row.
  public let attribution: String?

  public init(
    uuid: UUID?, aphiaID: Int?, title: String, subtitle: String? = nil,
    attribution: String? = nil
  ) {
    self.uuid = uuid
    self.aphiaID = aphiaID
    self.title = title
    self.subtitle = subtitle
    self.attribution = attribution
  }

  init(_ entry: SpeciesLifeListEntry) {
    self.init(
      uuid: entry.uuid, aphiaID: nil,
      title: SpeciesNames.displayName(
        scientificName: entry.scientificName, commonName: entry.commonName),
      subtitle: entry.commonName == nil ? SpeciesNames.rankLabel(entry.rank) : entry.scientificName)
  }

  init(_ suggestion: SpeciesSuggestion) {
    self.init(
      uuid: suggestion.uuid, aphiaID: suggestion.aphiaId,
      title: SpeciesNames.displayName(
        scientificName: suggestion.scientificName, commonName: suggestion.commonName),
      subtitle: suggestion.commonName == nil
        ? SpeciesNames.rankLabel(suggestion.rank) : suggestion.scientificName,
      attribution: suggestion.attribution.isEmpty ? nil : suggestion.attribution)
  }
}

/// What a picker's search found on the server: the diver's records the phone's rows do not
/// already offer, and the listings a contact picker offers after them.
public struct PickerFound: Hashable, Sendable {
  public var rows: [FormPickerRow]
  public var listings: [ContactListing]

  public init(rows: [FormPickerRow] = [], listings: [ContactListing] = []) {
    self.rows = rows
    self.listings = listings
  }
}
