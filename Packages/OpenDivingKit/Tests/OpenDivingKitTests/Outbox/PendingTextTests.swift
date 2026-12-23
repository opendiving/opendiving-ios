import Foundation
import Testing

@testable import OpenDivingKit

/// The pending section's rows and the pending screen's words, over items built by hand.
struct PendingTextTests {
  private static let start = DiveTimestamp(wireValue: "2026-10-25T09:30:00+03:00")!

  private static func item(_ operation: OutboxOperation, state: OutboxItemState? = nil)
    -> OutboxItem
  {
    var item = OutboxItem(operation: operation, sequence: 1, marked: false)
    if let state { item.state = state }
    return item
  }

  private static let dive = item(
    .createDive(DiveCreate(diveNumber: 42, startTime: start, submergedTime: 2700)))
  private static let site = item(.createDiveSite(DiveSiteCreate(name: "Blue Hole")))
  private static let person = item(.createPerson(PersonCreate(name: "Sam")))
  private static let refused = OutboxItemState.failed(
    OutboxFailure(kind: .refused, status: 422, message: "Name is required."))

  @Test func theWritesRowNamesWhatIsWaitingInPlainWords() {
    #expect(
      PendingText.waiting([Self.person, Self.site, Self.dive])
        == "A dive, a site and a person waiting to sync")
    #expect(
      PendingText.waiting([Self.dive, Self.dive, Self.site]) == "2 dives and a site waiting to sync"
    )
    #expect(PendingText.waiting([Self.site]) == "A site waiting to sync")
  }

  @Test func theWritesRowLeavesOutFailuresAndADraftsOwnWrites() {
    let failed = Self.item(.createDiveSite(DiveSiteCreate(name: "")), state: Self.refused)
    let draft = Self.item(.createDiveDraft(DiveDraftWrite()))
    let discard = Self.item(.deleteDiveDraft(.server(UUID())))
    #expect(PendingText.waiting([failed, draft, discard]) == nil)
  }

  @Test func aDraftsOwnWritesAreListedOnlyOnceOneFails() {
    let ref = RecordRef.server(UUID())
    let writes: [OutboxOperation] = [
      .createDiveDraft(DiveDraftWrite()), .updateDiveDraft(ref, DiveDraftWrite()),
      .deleteDiveDraft(ref),
    ]
    for write in writes {
      #expect(!Self.item(write).isListed)
      #expect(Self.item(write, state: Self.refused).isListed)
    }
    #expect(Self.dive.isListed)
    #expect(
      Self.item(
        .logDive(fromDraft: ref, DiveCreate(diveNumber: 1, startTime: Self.start, submergedTime: 0))
      )
      .isListed)
  }

  @Test func theSummaryOmitsEveryRowThatCountsNothing() {
    #expect(PendingSummary(items: [], notices: [], unreadable: 0, files: 0).isEmpty)
    let failed = Self.item(.createDiveSite(DiveSiteCreate(name: "")), state: Self.refused)
    let notice = OutboxNotice(kind: .dive, sentence: OutboxText.landedUnreadable)
    let summary = PendingSummary(
      items: [Self.dive, Self.site, Self.person, failed], notices: [notice], unreadable: 1,
      files: 2, downloads: 3)
    #expect(
      summary.rows.map(\.text) == [
        "A dive, a site and a person waiting to sync", "1 could not be saved",
        "Saved, but this version could not read the server's answer.",
        "Saved by another version of the app", "2 files waiting", "3 dives waiting to upload",
      ])
  }

  @Test func theSignInRowCountsDivesThenAnythingElseThenHides() {
    func row(items: [OutboxItem] = [], unreadable: Int = 0, files: Int = 0) -> String? {
      PendingText.signedOutWaiting(items: items, unreadable: unreadable, files: files)
    }
    #expect(row() == nil)
    #expect(row(items: [Self.dive]) == "1 dive waiting to sync")
    #expect(row(items: [Self.dive, Self.dive, Self.site], files: 2) == "2 dives waiting to sync")
    #expect(row(items: [Self.site]) == "1 item waiting to sync")
    #expect(row(items: [Self.site], unreadable: 1, files: 1) == "3 items waiting to sync")
  }

  @Test func anItemIsNamedByItsRecord() {
    #expect(PendingText.title(of: Self.dive) == "Dive 42, Oct 25, 2026, 09:30")
    #expect(PendingText.title(of: Self.site) == "Dive site: Blue Hole")
    #expect(
      PendingText.title(of: Self.item(.updateDive(.server(UUID()), DiveUpdate())))
        == "Changes to a dive")
    #expect(
      PendingText.title(of: Self.item(.createDiveDraft(DiveDraftWrite())))
        == "Draft: Untitled draft")
  }

  @Test func aMovedItemSaysWhatItLeftOut() {
    var moved = Self.dive
    #expect(PendingText.dropped(moved) == nil)
    moved.dropped = [.diveSite]
    #expect(
      PendingText.dropped(moved)
        == "Logged before your account was known; the dive site it named was left out")
    var trip = Self.item(.createTrip(TripCreate(name: "Dahab")))
    trip.dropped = [.person, .contact]
    #expect(
      PendingText.dropped(trip)
        == "Saved before your account was known; the person and the contact it named were left out"
    )
  }

  @Test func theDiscardConfirmationNamesWhatItReleases() {
    #expect(
      PendingText.discardMessage(released: ["Dive 42"], withdrawn: [], logged: [])
        == "It is removed from this phone and never reaches the server. Dive 42 goes on without it."
    )
    #expect(
      PendingText.discardMessage(released: [], withdrawn: ["A", "B"], logged: ["Dive 7"])
        == "It is removed from this phone and never reaches the server. A and B are discarded"
        + " with it. Dive 7 is logged as a new dive.")
  }

  @Test func theForgetConfirmationCountsWhatHasNotReachedTheServer() {
    var summary = OutboxSummary()
    #expect(KeptText.forgetMessage(summary) == nil)
    summary.dives = 2
    #expect(
      KeptText.forgetMessage(summary)
        == "2 dives have not been saved to the server and will be lost.")
    summary = OutboxSummary()
    summary.others = 1
    #expect(
      KeptText.forgetMessage(summary)
        == "1 other change has not been saved to the server and will be lost.")
    summary.downloads = 3
    summary.files = 1
    #expect(
      KeptText.forgetMessage(summary)
        == "1 other change, 3 downloaded dives and 1 file to import have not been saved to the"
        + " server and will be lost.")
  }

  @Test func theMoreTabsWritesAreNamedInThePendingWords() {
    let ref = RecordRef.server(UUID())
    let card = CertificationCardUpload(side: .front, filename: "f.jpg", contentType: "image/jpeg")
    let items = [
      Self.item(.updateGearItem(ref, GearItemUpdate(archived: true))),
      Self.item(.deleteGearSet(ref)),
      Self.item(.putCertificationFile(ref, card)),
      Self.item(.deleteCertificationFile(ref, .back)),
      Self.item(.createCertification(CertificationCreate(agency: "padi", name: "Rescue"))),
      Self.item(
        .updateServiceSchedule(ref, gearItem: ref, GearServiceScheduleUpdate(active: false))),
    ]
    #expect(
      PendingText.waiting(items)
        == "A piece of gear, a service schedule, a certification, a card image and 2 deletions"
        + " waiting to sync")
    #expect(PendingText.title(of: items[0]) == "Archived gear")
    #expect(PendingText.title(of: items[1]) == "A deleted gear set")
    #expect(PendingText.title(of: items[2]) == "Card image, front")
    #expect(PendingText.title(of: items[4]) == "Certification: Rescue")
    #expect(PendingText.title(of: items[5]) == "A paused service schedule")
    #expect(
      PendingText.title(of: Self.item(.updatePerson(ref, PersonUpdate(name: "Sam"))))
        == "Changes to person: Sam")
  }

  @Test func aWriteThatFoundNoServerSaysOfflineOnlyWithNoRoute() {
    #expect(OutboxText.waiting(hasRoute: false) == (OutboxText.offline, OutboxText.offlineDetail))
    #expect(
      OutboxText.waiting(hasRoute: true)
        == (OutboxText.serverUnreachable, OutboxText.serverUnreachableDetail))
  }

  @Test func theLastSyncSaysItsDayAgainstNowsAndNeverBeforeTheFirst() throws {
    let utc = try #require(TimeZone(identifier: "UTC"))
    // 2026-10-25 14:02 UTC.
    let synced = Date(timeIntervalSince1970: 1_792_936_920)
    #expect(PendingText.lastSynced(nil) == "Not synced on this phone yet")
    #expect(
      PendingText.lastSynced(synced, in: utc, relativeTo: synced.addingTimeInterval(3600))
        == "Last synced today, 14:02")
    #expect(
      PendingText.lastSynced(synced, in: utc, relativeTo: synced.addingTimeInterval(86_400))
        == "Last synced yesterday, 14:02")
    #expect(
      PendingText.lastSynced(synced, in: utc, relativeTo: synced.addingTimeInterval(3 * 86_400))
        == "Last synced Oct 25, 2026, 14:02")
  }
}
