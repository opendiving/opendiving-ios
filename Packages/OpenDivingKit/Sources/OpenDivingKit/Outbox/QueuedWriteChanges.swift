import Foundation

/// What a queued write sends, a row per field: each labelled as the dive form labels it, or else
/// from its name made readable, its value in the account's units and naming the records it
/// points at, beside what the phone's copy of the record holds where it keeps one. Read off the
/// write's own body, so every kind of write has one without words of its own.
public struct QueuedWriteChanges: Hashable, Sendable {
  public static let title = "Changes"
  /// An empty value, as the app's figures draw one.
  public static let empty = "-"
  public static let gone = "This change is no longer waiting to sync."
  public static let discard = "Discard changes"

  public struct Row: Hashable, Sendable, Identifiable {
    public let id: String
    public let label: String
    /// What the record held: the phone's copy of the field, or ``QueuedWriteChanges/empty``
    /// where the copy lacks it or the write creates the record. Nil where the phone keeps no
    /// copy, which says nothing about what the record held.
    public let before: String?
    public let after: String

    public var changes: Bool { before.map { $0 != after } ?? false }

    /// What VoiceOver reads: *Maximum depth, was empty, becomes 32 m*, or the label and what
    /// is sent where the phone keeps no copy.
    public var spoken: String {
      let said = { $0 == QueuedWriteChanges.empty ? "empty" : $0 }
      guard let before else { return label + ", " + said(after) }
      return label + ", was " + said(before) + ", becomes " + said(after)
    }
  }

  public let rows: [Row]
  /// What a write that sends no fields does.
  public let note: String?
}

extension OutboxModel {
  /// What `item` sends, against the phone's copies and lookups as they are now.
  public func changes(_ item: OutboxItem) -> QueuedWriteChanges {
    let stores = AccountStores.current(session)
    let names = stores.map {
      QueuedWriteChanges.names(LookupTables(cache: $0.cache, items: items), items: items)
    }
    let copy = stores.flatMap { QueuedWriteChanges.copy(of: item.operation, in: $0.cache) }
    return QueuedWriteChanges(
      item.operation, copy: copy, names: names ?? [:], units: session.units)
  }
}

extension QueuedWriteChanges {
  init(
    _ operation: OutboxOperation, copy: (any Encodable)?, names: [String: String],
    units: UnitPreferences
  ) {
    let format = Format(names: names, units: units, kind: operation.kind)
    guard let body = operation.body else {
      self.init(rows: [], note: Self.note(operation))
      return
    }
    let after = Self.fields(body)
    let before = copy.map(Self.fields)
    let order = Self.order(body)
    func position(_ key: String) -> Int {
      order.firstIndex(of: Self.normalized(key)) ?? order.firstIndex(of: key) ?? order.count
    }
    let keys = after.keys.sorted { (position($0), $0) < (position($1), $1) }
    let rows = keys.compactMap { key -> Row? in
      guard let value = after[key] else { return nil }
      let was: String? =
        if let before {
          (before[key] ?? before[Self.normalized(key)]).map { format.text($0, key: key) }
            ?? Self.empty
        } else if operation.isCreate {
          Self.empty
        } else {
          nil
        }
      return Row(
        id: key, label: format.label(key), before: was, after: format.text(value, key: key))
    }
    self.init(rows: rows, note: nil)
  }

  /// Every record the lookups name, by the spelling a body gives its reference. A copy's
  /// references are `UUID`s, which encode in capitals, so a reference is looked up lowercased.
  static func names(_ tables: LookupTables, items: [OutboxItem]) -> [String: String] {
    var names: [String: String] = [:]
    func add(_ ref: RecordRef, _ name: String) {
      switch ref {
      case .server(let uuid): names[uuid.uuidString.lowercased()] = name
      case .local(let uuid): names[RecordRef.localPrefix + uuid.uuidString.lowercased()] = name
      }
    }
    for row in tables.diveSites + tables.namedSites { add(row.ref, row.name) }
    for row in tables.trips { add(row.ref, row.name) }
    for row in tables.people { add(row.ref, row.name) }
    for row in tables.courses { add(row.ref, row.name) }
    for row in tables.contacts { add(row.ref, row.name) }
    for row in tables.gearItems { add(row.ref, row.name) }
    for row in tables.gearSets { add(row.ref, row.name) }
    // The lookups leave a refused create out, but what waits behind it still names it.
    for item in items where item.isFailed {
      guard let ref = item.creates, let body = item.operation.body,
        case .string(let name) = fields(body)["name"]
      else { continue }
      add(ref, name)
    }
    return names
  }

  /// The phone's copy of the record an update changes.
  static func copy(of operation: OutboxOperation, in cache: AccountCache) -> (any Encodable)? {
    switch operation {
    case .updateDive(let ref, _): ref.serverUUID.flatMap { cache.dive($0)?.value.dive }
    case .updateDiveSite(let ref, _): ref.serverUUID.flatMap { cache.site($0)?.value.site }
    case .updateTrip(let ref, _): ref.serverUUID.flatMap { cache.trip($0)?.value.trip }
    case .updatePerson(let ref, _): ref.serverUUID.flatMap { cache.record(.person, $0)?.value }
    case .updateCourse(let ref, _): ref.serverUUID.flatMap { cache.record(.course, $0)?.value }
    case .updateGearItem(let ref, _):
      ref.serverUUID.flatMap { cache.record(.gearItem, $0)?.value }
    case .updateCertification(let ref, _):
      ref.serverUUID.flatMap { cache.record(.certification, $0)?.value }
    default: nil
    }
  }

  private static func note(_ operation: OutboxOperation) -> String? {
    switch operation {
    case .saveDiveSite: "Adds the site to your dive sites."
    case .disconnectPerson: "Ends your connection with this person."
    case .deleteCertificationFile: "Removes the card image from the server."
    default: "Deletes it from the server. Nothing else is sent."
    }
  }

  /// A body's members by their key on the wire, a dive copy's and a draft's own values among
  /// them.
  private static func fields(_ value: any Encodable) -> [String: Field] {
    guard let data = try? APICoding.encoder().encode(value),
      case .object(var members) = try? JSONDecoder().decode(Field.self, from: data)
    else { return [:] }
    for nested in ["dive", "values"] {
      if case .object(let inner) = members.removeValue(forKey: nested) {
        members.merge(inner) { outer, _ in outer }
      }
    }
    return members
  }

  /// The body's members in the order its type declares them.
  private static func order(_ value: Any) -> [String] {
    Mirror(reflecting: value).children.flatMap { child -> [String] in
      guard let label = child.label else { return [] }
      return label == "values" ? order(child.value) : [snakeCase(label)]
    }
  }

  /// `dive_site_uuids` as `dive_sites`, `trip_uuid` as `trip`.
  static func normalized(_ key: String) -> String {
    if key.hasSuffix("_uuids") { return key.dropLast(6) + "s" }
    if key.hasSuffix("_uuid") { return String(key.dropLast(5)) }
    return key
  }

  private static func snakeCase(_ name: String) -> String {
    name.reduce(into: "") { result, character in
      if character.isUppercase {
        result += "_" + character.lowercased()
      } else {
        result.append(character)
      }
    }
  }
}

/// A JSON value as a body or a copy encodes it.
private indirect enum Field: Decodable {
  case null
  case bool(Bool)
  case number(Double)
  case string(String)
  case array([Field])
  case object([String: Field])

  init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    if container.decodeNil() {
      self = .null
    } else if let value = try? container.decode(Bool.self) {
      self = .bool(value)
    } else if let value = try? container.decode(Double.self) {
      self = .number(value)
    } else if let value = try? container.decode(String.self) {
      self = .string(value)
    } else if let value = try? container.decode([Field].self) {
      self = .array(value)
    } else {
      self = .object(try container.decode([String: Field].self))
    }
  }
}

/// How a field's key and value read.
private struct Format {
  let names: [String: String]
  let units: UnitPreferences
  let kind: OutboxRecordKind

  /// A dive's write or its draft's, which share the dive form's fields and words.
  private var isDive: Bool { kind == .dive || kind == .diveDraft }

  func label(_ key: String) -> String {
    if isDive, let field = DiveFormField(rawValue: key) {
      return field.label
    }
    switch key {
    case "start_time": return "Start time"
    case "submerged_time": return "Dive time"
    default:
      let words = QueuedWriteChanges.normalized(key).replacingOccurrences(of: "_", with: " ")
      return words.prefix(1).uppercased() + words.dropFirst()
    }
  }

  func text(_ field: Field, key: String) -> String {
    switch field {
    case .null: return QueuedWriteChanges.empty
    case .bool(let value): return value ? "Yes" : "No"
    case .number(let value): return number(value, key: key)
    case .string(let value): return string(value, key: key)
    case .array(let items):
      guard !items.isEmpty else { return QueuedWriteChanges.empty }
      let named = items.compactMap { item -> String? in
        switch item {
        case .object(let members): name(members)
        case .array: nil
        default: text(item, key: key)
        }
      }
      return named.count == items.count
        ? named.joined(separator: ", ")
        : DiveDetailText.countNoun(items.count, "entry", plural: "entries")
    case .object(let members):
      if let name = name(members) { return name }
      if case .number(let latitude) = members["latitude"],
        case .number(let longitude) = members["longitude"],
        let position = CoordinateFormat.format(latitude: latitude, longitude: longitude)
      {
        return position
      }
      return members.keys.sorted().compactMap { member in
        members[member].map { label(member) + ": " + text($0, key: member) }
      }.joined(separator: ", ")
    }
  }

  private func name(_ members: [String: Field]) -> String? {
    for key in ["name", "title", "common_name", "scientific_name", "filename"] {
      if case .string(let value) = members[key], !value.isEmpty { return value }
    }
    for (key, value) in members where key.hasSuffix("uuid") {
      if case .string(let ref) = value, let name = names[ref.lowercased()] { return name }
    }
    return nil
  }

  private func number(_ value: Double, key: String) -> String {
    if key.contains("depth") { return UnitFormat.depth(value, units) }
    if key.hasSuffix("temperature") { return UnitFormat.temperature(value, units) }
    if key == "weight" || key.hasSuffix("_weight") { return UnitFormat.weight(value, units) }
    if key.hasSuffix("pressure") { return UnitFormat.pressure(value, units) }
    if key == "visibility" { return UnitFormat.visibility(value, units) }
    if key == "altitude" { return UnitFormat.altitude(value, units) }
    if key == "submerged_time" { return DateText.minutes(seconds: value) }
    if key == "rating" { return NumberText.plain(value) + " / 5" }
    if key == "latitude" || key == "longitude" { return CoordinateFormat.decimal(value) }
    return NumberText.plain(value)
  }

  private func string(_ value: String, key: String) -> String {
    if let name = names[value.lowercased()] { return name }
    if value.hasPrefix(RecordRef.localPrefix) || UUID(uuidString: value) != nil {
      return "A record not on this phone"
    }
    if value.isEmpty { return QueuedWriteChanges.empty }
    switch key {
    case "water_type": return VocabularyLabels.waterType(value)
    case "type" where isDive: return VocabularyLabels.diveType(value)
    case "type" where kind == .gearItem: return VocabularyLabels.gearType(value) ?? value
    case "current": return VocabularyLabels.current(value)
    case "waves": return VocabularyLabels.waves(value)
    case "weather": return VocabularyLabels.weather(value)
    case "entry_type": return VocabularyLabels.entryType(value)
    case "role": return VocabularyLabels.personRole(value)
    case "agency": return VocabularyLabels.certificationAgency(value) ?? value
    default: break
    }
    if key.hasSuffix("_time"), let timestamp = decoded(DiveTimestamp.self, value) {
      return DateText.diveDateTime(timestamp)
    }
    if key.hasSuffix("_on") || key.hasSuffix("_date"), let day = decoded(CalendarDate.self, value) {
      return DateText.date(day)
    }
    return value
  }

  private func decoded<Value: Decodable>(_ type: Value.Type, _ text: String) -> Value? {
    guard let data = try? JSONEncoder().encode(text) else { return nil }
    return try? JSONDecoder().decode(type, from: data)
  }
}

extension OutboxOperation {
  /// The body it sends, local refs and all; nil for a write that sends none.
  var body: (any Encodable)? {
    switch self {
    case .createDive(let body), .logDive(_, let body): body
    case .updateDive(_, let body): body
    case .createDiveSite(let body): body
    case .updateDiveSite(_, let body): body
    case .createPerson(let body): body
    case .updatePerson(_, let body): body
    case .createTrip(let body): body
    case .updateTrip(_, let body): body
    case .createCourse(let body): body
    case .updateCourse(_, let body): body
    case .createContact(let body): body
    case .updateContact(_, let body): body
    case .createGearItem(let body): body
    case .updateGearItem(_, let body): body
    case .createGearSet(let body): body
    case .updateGearSet(_, let body): body
    case .createServiceSchedule(let body): body
    case .updateServiceSchedule(_, _, let body): body
    case .createServiceRecord(let body): body
    case .updateServiceRecord(_, _, let body): body
    case .createCertification(let body): body
    case .updateCertification(_, let body): body
    case .putCertificationFile(_, let upload): upload
    case .createDiveDraft(let body), .updateDiveDraft(_, let body): body
    case .deleteDive, .deleteDiveSite, .saveDiveSite, .deletePerson, .disconnectPerson,
      .deleteTrip, .deleteCourse, .deleteContact, .deleteGearItem, .deleteGearSet,
      .deleteServiceSchedule, .deleteServiceRecord, .deleteCertification,
      .deleteCertificationFile, .deleteDiveDraft:
      nil
    }
  }
}
