import Foundation

/// Where the phone keeps the copies of one kind of record page, which kept lists the page shows
/// beside the record, which go when it goes, and which kept lists its own row then leaves.
public struct KeptRecordKind<Record: Codable & Sendable>: Sendable {
  let folder: String
  let uuid: @Sendable (Record) -> UUID
  let dropRow: @Sendable (AccountCache, UUID) -> Void
  let lists: @Sendable (UUID) -> [String]
}

extension KeptRecordKind where Record == GearItemRead {
  /// A gear item's page, with its dives and its service.
  public static var gearItem: Self {
    Self(
      folder: "gear-items", uuid: \.uuid, dropRow: { $0.dropRow($1, from: .gearItems) },
      lists: { uuid in
        [
          PageCacheKey<DiveListItem>.gearItemDives(uuid).name,
          PageCacheKey<GearServiceScheduleRead>.gearServiceSchedules(uuid).name,
          PageCacheKey<GearServiceRecordRead>.gearServiceRecords(uuid).name,
        ]
      })
  }
}

extension KeptRecordKind where Record == CourseRead {
  /// A course's page, with its dives and the certifications it issued.
  public static var course: Self {
    Self(
      folder: "courses", uuid: \.uuid, dropRow: { $0.dropRow($1, from: .courses) },
      lists: { uuid in
        [
          PageCacheKey<DiveListItem>.courseDives(uuid).name,
          PageCacheKey<CertificationRead>.courseCertifications(uuid).name,
        ]
      })
  }
}

extension KeptRecordKind where Record == CertificationRead {
  /// A certification's pane.
  public static var certification: Self {
    Self(
      folder: "certifications", uuid: \.uuid,
      dropRow: {
        $0.dropRow(
          $1, from: .certifications,
          andThoseNamed: [PageCacheKey<CertificationRead>.courseCertificationsPrefix])
      },
      lists: { _ in [] })
  }
}

extension KeptRecordKind where Record == PersonRead {
  /// A person's page, with the dives together.
  public static var person: Self {
    Self(
      folder: "people", uuid: \.uuid, dropRow: { $0.dropRow($1, from: .people) },
      lists: { [PageCacheKey<DiveListItem>.personDives($0).name] })
  }
}

extension KeptRecordKind where Record == SpeciesPage {
  /// A species' page, with the dives it was seen on and their sites.
  public static var species: Self {
    Self(
      folder: "species", uuid: \.species.uuid, dropRow: { $0.dropRow($1, from: .lifeList) },
      lists: { uuid in
        [
          PageCacheKey<DiveListItem>.speciesDives(uuid).name,
          PageCacheKey<DiveSiteSearchRow>.speciesDiveSites(uuid).name,
        ]
      })
  }
}
