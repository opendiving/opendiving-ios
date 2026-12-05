import Foundation
import OpenDivingKit
import SwiftUI
import Testing
import UIKit

@testable import OpenDiving

@MainActor
struct DiveProfileChartViewTests {
  /// One chart of every computer: each charted recording's profile is asked for, and a
  /// recording added to the dive is asked for in place, without the card resetting its identity.
  @Test func everyRecordingsProfileIsRequested() async throws {
    let dive = UUID()
    let first = recording(0, "Perdix 3")
    let second = recording(1, "Suunto Ocean")
    let profile = ProfileChartPlot.previewJSON
    let transport = StubTransport { _ in .json(profile) }
    let shown = Shown(recordings: [first])
    let host = UIHostingController(
      rootView: ChangingChart(dive: dive, shown: shown)
        .environment(Session.stub(transport: transport)))

    let scene = try #require(
      UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    window.rootViewController = host
    window.makeKeyAndVisible()
    defer { window.isHidden = true }

    let route = { (recording: UUID) in
      "GET dive/\(dive.uuidString.lowercased())/recording/\(recording.uuidString.lowercased())/profile"
    }
    try await waitUntil { transport.requests.map(StubTransport.routeKey).contains(route(first.id)) }

    shown.recordings = [first, second]
    try await waitUntil {
      transport.requests.map(StubTransport.routeKey).contains(route(second.id))
    }
    #expect(
      Set(transport.requests.map(StubTransport.routeKey).suffix(2))
        == [route(first.id), route(second.id)])
  }

  private func recording(_ position: Int, _ name: String)
    -> DiveDetailContent.Profile.ChartedRecording
  {
    DiveDetailContent.Profile.ChartedRecording(
      computer: ProfileComputer(
        id: UUID(), name: name, initials: RecordingLabels.initials(name), position: position),
      start: 0, description: "")
  }

  private func waitUntil(_ condition: () -> Bool) async throws {
    for _ in 0..<100 {
      if condition() { return }
      try await Task.sleep(for: .milliseconds(50))
    }
    Issue.record("Timed out")
  }
}

@MainActor
@Observable
private final class Shown {
  var recordings: [DiveDetailContent.Profile.ChartedRecording]

  init(recordings: [DiveDetailContent.Profile.ChartedRecording]) {
    self.recordings = recordings
  }
}

private struct ChangingChart: View {
  let dive: UUID
  let shown: Shown

  var body: some View {
    DiveProfileChartView(diveUUID: dive, recordings: shown.recordings, cylinderLabels: [1])
  }
}
