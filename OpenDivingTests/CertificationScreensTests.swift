import OpenDivingKit
import SwiftUI
import Testing
import UIKit

@testable import OpenDiving

/// The profile's certifications: what the list and the pane say when they cannot show, the pane
/// hosted, and the form hosted on each of its openings.
@MainActor
struct CertificationScreensTests {
  private func host(_ view: some View) -> UIView? {
    let session = Session.stub(transport: StubTransport(routes: [:]))
    let host = UIHostingController(
      rootView: NavigationStack { view }.environment(session)
        .environment(OutboxModel(session: session)).environment(InboxModel(session: session)))
    host.loadViewIfNeeded()
    host.view.layoutIfNeeded()
    return host.viewIfLoaded
  }

  @Test func offlineTheListAndThePaneSayTheyShowOnceTheServerCanBeReached() {
    #expect(ProfileCards.failure(.noRoute) == OfflineText.certificationsNotShown)
    #expect(
      ProfileCards.failure(.http(status: 500, message: nil))
        == "Failed to load certifications. Please try again.")
    #expect(CertificationSheet.failure(.noRoute) == OfflineText.certificationNotShown)
  }

  @Test func thePaneHostsWithAUUID() {
    #expect(host(CertificationSheet(certificationUUID: UUID())) != nil)
  }

  @Test func theFormHostsOnACreateAndOnARefusedWrite() {
    #expect(host(CertificationFormView(mode: .create)) != nil)
    #expect(host(CertificationFormView(mode: .failed(item: UUID(), record: UUID()))) != nil)
  }
}
