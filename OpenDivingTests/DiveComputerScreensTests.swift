import Foundation
import OpenDivingKit
import SwiftUI
import Testing

@testable import OpenDiving

/// The dive computer screen, the download button and a computer's page, over a session that has
/// loaded its account.
@MainActor
struct DiveComputerScreensTests {
  private typealias F = OfflineFixtures

  private func loaded() async throws -> Session {
    let session = F.signedIn(
      F.directory(),
      transport: StubTransport { request in F.account(request) ?? F.notFound })
    try await session.loadAccount()
    return session
  }

  private let perdix = DiveComputerIdentity(
    family: .shearwaterPetrel, vendor: "Shearwater", product: "Perdix 3", serial: "D9772626",
    firmware: "93", familyNumber: 0, modelNumber: 14)

  @Test func theScreenDrawsWithAPairedComputer() async throws {
    let session = try await loaded()
    let origin = try #require(session.state.origin)
    let account = try #require(session.user?.uuid)
    try DiveComputerStore(store: session.store, origin: origin, account: account)
      .save(DiveComputerRecord(identity: perdix, lastDownloaded: Date()))
    let engine = DiveComputerEngine(
      session: session, makeLink: { LibDCDiveComputerLink(manager: nil, defaults: .standard) },
      generator: DiveComputerView.generator)
    let window = F.window(
      NavigationStack {
        DiveComputerScreen(downloads: DiveComputerDownloads(engine: engine))
      }
      .environment(session))
    defer { window?.isHidden = true }
    #expect(window != nil)
  }

  @Test func theDownloadButtonDrawsEachState() {
    let states: [DiveComputerButtonContent?] = [
      nil,
      .init(ring: .indeterminate, state: .working, accessibilityValue: "Connecting"),
      .init(ring: .indeterminate, state: .working, accessibilityValue: DiveComputerText.busy),
      .init(
        ring: .fraction(0.4), state: .working, accessibilityValue: "Downloading 2 of 5 new dives"),
      .init(ring: .fraction(1), state: .succeeded, accessibilityValue: "2 dives downloaded."),
      .init(ring: .fraction(1), state: .failed, accessibilityValue: "The download failed."),
    ]
    let window = F.window(
      VStack {
        ForEach(states, id: \.self) { DiveComputerDownloadButtonLabel(content: $0) {} }
        // Marked: a paired computer awaits its question.
        DiveComputerDownloadButtonLabel(content: nil, asks: true) {}
      })
    defer { window?.isHidden = true }
    #expect(window != nil)
  }

  /// Opened by a tap on the question's notification, over a computer that awaits it: the row's
  /// line and the button's mark say so.
  @Test func theScreenOpenedForAComputersQuestionDraws() async throws {
    let session = try await loaded()
    let origin = try #require(session.state.origin)
    let account = try #require(session.user?.uuid)
    let record = DiveComputerRecord(identity: perdix, peripheral: UUID())
    try DiveComputerStore(store: session.store, origin: origin, account: account).save(record)
    let engine = DiveComputerEngine(
      session: session, makeLink: { LibDCDiveComputerLink(manager: nil, defaults: .standard) },
      generator: DiveComputerView.generator)
    let downloads = DiveComputerDownloads(engine: engine)
    let window = F.window(
      NavigationStack {
        DiveComputerScreen(downloads: downloads, asking: record.id)
      }
      .environment(session))
    defer { window?.isHidden = true }
    #expect(window != nil)
    #expect(downloads.asksWhichDives)
    #expect(downloads.model.status(record) == DiveComputerText.awaitsQuestion)
    #expect(DiveComputerPageContent(record).awaitsQuestion != nil)
  }

  @Test func aComputersPageDraws() async throws {
    let session = try await loaded()
    let engine = DiveComputerEngine(
      session: session, makeLink: { LibDCDiveComputerLink(manager: nil, defaults: .standard) },
      generator: DiveComputerView.generator)
    let window = F.window(
      NavigationStack {
        DiveComputerPage(
          model: DiveComputerModel(engine: engine),
          record: DiveComputerRecord(identity: perdix, lastDownloaded: Date())
        ) {}
      }
      .environment(session))
    defer { window?.isHidden = true }
    #expect(window != nil)
  }

  /// The question and the list draw over a model with no walk at them, the bar under the list
  /// drawing nothing.
  @Test func theQuestionAndTheListDraw() async throws {
    let session = try await loaded()
    let engine = DiveComputerEngine(
      session: session, makeLink: { LibDCDiveComputerLink(manager: nil, defaults: .standard) },
      generator: DiveComputerView.generator)
    let model = DiveComputerModel(engine: engine)
    let window = F.window(
      NavigationStack {
        Form {
          DiveQuestionSection(model: model)
          ChooseDivesSections(model: model)
        }
        .safeAreaInset(edge: .bottom) { ChosenDivesBar(model: model) }
      }
      .environment(session))
    defer { window?.isHidden = true }
    #expect(window != nil)
    #expect(model.choice == nil)
  }

  @Test func waitingToSyncDrawsADownloadThatWaits() async throws {
    let session = try await loaded()
    let engine = DiveComputerEngine(
      session: session, makeLink: { LibDCDiveComputerLink(manager: nil, defaults: .standard) },
      generator: DiveComputerView.generator)
    let window = F.window(
      NavigationStack { PendingScreen() }
        .environment(session).environment(OutboxModel(session: session))
        .environment(InboxModel(session: session)).environment(engine))
    defer { window?.isHidden = true }
    #expect(window != nil)
  }
}
