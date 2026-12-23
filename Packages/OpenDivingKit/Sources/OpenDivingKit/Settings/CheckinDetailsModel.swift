import Foundation
import Observation

/// The check-in details a dive shop's desk asks for, edited as one form with one save.
///
/// Nothing is offered for saving until `GET /user/checkin-details` has answered: a draft seeded
/// from a read that never arrived would send itself empty and clear what is stored. A save sends
/// only the groups the draft changed. Every call is direct and online only, through
/// ``Session/routedClient()``; a refusal is the API's sentence, and what was typed stays. The
/// portrait is sent after the fields.
@MainActor
@Observable
public final class CheckinDetailsModel {
  /// The details as the server last answered them; nil until the first read lands.
  public private(set) var details: CheckinDetailsRead?
  public private(set) var isLoading = false
  /// Why the read failed, until the next one starts.
  public private(set) var loadFailure: String?
  /// What the form edits. A save puts it back as the server answered.
  public var draft = CheckinDetailsDraft()
  public private(set) var isSaving = false
  /// Why the last save did not finish, until the next one starts.
  public private(set) var saveFailure: String?
  /// What the last save found it could not send, by box.
  public private(set) var problems: [CheckinField: String] = [:]
  /// *About You*'s 7:9 portrait.
  public let portrait: PictureFieldModel

  @ObservationIgnored private let session: Session

  public init(session: Session) {
    self.session = session
    portrait = PictureFieldModel(kind: .portrait, session: session)
  }

  /// The address the diver signs in with, which the email box offers to fill itself with.
  public var signInEmail: String? { session.user?.email }

  /// Reads the details, unless they have already been read.
  public func load() async {
    guard details == nil, !isLoading else { return }
    isLoading = true
    loadFailure = nil
    defer { isLoading = false }
    do {
      let answer = try await session.routedClient().checkinDetails()
      details = answer
      draft = CheckinDetailsDraft(answer)
    } catch is CancellationError {
      // The screen left mid-read; the next load asks again.
    } catch {
      loadFailure = APIError(error).message
    }
  }

  /// Reads the details each time a route appears while they are still unread, until the calling
  /// task is cancelled.
  public func followRoute() async {
    await session.connectivity.eachRouteAppearance { await load() }
  }

  /// Saves the groups the draft changed in one request, then the portrait if it changed. True
  /// once all of it has landed, or when nothing had changed; false with ``problems`` or
  /// ``saveFailure`` saying why. A portrait refused after the fields saved is false too, leaving
  /// only the portrait for the next save to send.
  @discardableResult
  public func save(today: CalendarDate = .today()) async -> Bool {
    guard let stored = details, !isSaving else { return false }
    saveFailure = nil
    let changed = draft.changedGroups(from: stored)
    problems = changed.reduce(into: [:]) { found, group in
      found.merge(draft.problems(for: group, today: today)) { $1 }
    }
    guard problems.isEmpty else { return false }
    guard !changed.isEmpty || portrait.edit != nil else { return true }
    guard case .signedIn = session.state else {
      saveFailure = APIError.signedOut.message
      return false
    }
    let saver = AccountStores.current(session)
    isSaving = true
    defer { isSaving = false }
    if !changed.isEmpty {
      let answer: CheckinDetailsRead
      do {
        answer = try await session.routedClient().updateCheckinDetails(draft.update(for: changed))
      } catch {
        saveFailure = APIError(error).message
        return false
      }
      details = answer
      draft = CheckinDetailsDraft(answer)
      // The kept sheet is the saving account's, written only while that account is the one
      // signed in. A sheet that could not be rewritten shows the old details until its next
      // refresh, which is no worse than before the save; the save itself landed.
      try? storesForAnswer(fetchedUnder: saver, session: session)?.checkinSheet
        .replaceDetails(with: answer)
    }
    if portrait.edit != nil {
      if let failure = await portrait.send() {
        saveFailure = portrait.kind.notSaved(failure, afterFields: !changed.isEmpty)
        return false
      }
      if let stores = storesForAnswer(fetchedUnder: saver, session: session),
        let client = try? session.routedClient()
      {
        try? await stores.checkinSheet.replacePortrait(
          version: session.user?.portraitSha256, using: client)
      }
    }
    return true
  }

  /// Whether another row can be added to the list `group` holds.
  public func canAddRow(to group: CheckinGroup) -> Bool {
    switch group {
    case .about: false
    case .insurance: draft.insurancePolicies.count < CheckinDetailsDraft.maxInsurancePolicies
    case .emergency: draft.emergencyContacts.count < CheckinDetailsDraft.maxEmergencyContacts
    }
  }
}
