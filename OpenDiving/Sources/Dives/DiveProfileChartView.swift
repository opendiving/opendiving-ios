import OpenDivingKit
import SwiftUI

/// Every charted recording's profile on one chart, inside the dive page's profile card, each
/// placed on the time axis the dive's recordings share. Loads them all together, keyed on the
/// recordings, so a dive stepped to with others redraws in place.
struct DiveProfileChartView: View {
  let diveUUID: UUID
  let recordings: [DiveDetailContent.Profile.ChartedRecording]
  /// Each of the dive's mixtures' `gas_number`, in the order the Tanks card lists them,
  /// so a pressure series or a gas switch is named `tank N` where one cylinder carries
  /// the label.
  let cylinderLabels: [Int?]

  @Environment(Session.self) private var session
  /// Each recording's load by its uuid; empty while they are under way.
  @State private var loads: [UUID: ProfileLoad] = [:]
  @State private var attempt = 0
  /// What the diver picked in the series grid; nil until they do, which shows the chart's
  /// default. Held here rather than in the plot, so the full screen shares it.
  @State private var picked: Set<ProfileSeries>?
  @State private var isFullScreen = false

  var body: some View {
    content
      .task(id: LoadKey(dive: diveUUID, recordings: recordings.map(\.id), attempt: attempt)) {
        loads = [:]
        let client = session.client
        let results = await withTaskGroup(of: (UUID, ProfileLoad).self) { group in
          for recording in recordings {
            group.addTask { [diveUUID] in
              (
                recording.id,
                await ProfileLoad.fetch(dive: diveUUID, recording: recording.id, from: client)
              )
            }
          }
          var results: [UUID: ProfileLoad] = [:]
          for await (id, load) in group { results[id] = load }
          return results
        }
        guard !Task.isCancelled else { return }
        loads = results
      }
      .onChange(of: recordings.map(\.id)) { picked = nil }
  }

  @ViewBuilder private var content: some View {
    let outcome = ProfileLoadOutcome(
      recordings: recordings, loads: loads, units: session.units, cylinders: cylinderLabels)
    if loads.isEmpty {
      BubbleSpinner()
        .frame(maxWidth: .infinity, minHeight: 200)
    } else if let chart = outcome.chart {
      VStack(alignment: .leading, spacing: 8) {
        if chart.hasSamples {
          ProfileChartPlot(
            chart: chart, shown: shown(chart), mode: .card(openFullScreen: { isFullScreen = true }))
        } else {
          note(outcome.noSamplesNote)
        }
        unloaded(outcome)
      }
      .fullScreenCover(isPresented: $isFullScreen) {
        ProfileFullScreenView(chart: chart, shown: shown(chart))
      }
    } else {
      unloaded(outcome)
    }
  }

  private func shown(_ chart: ProfileChart) -> Binding<Set<ProfileSeries>> {
    // Worked out once, rather than at each of the grid's many reads of the binding.
    let fallback = chart.defaultSeries
    return Binding {
      picked ?? fallback
    } set: {
      picked = $0
    }
  }

  /// What became of each recording that did not load, and *Try again* where asking again could
  /// help.
  @ViewBuilder private func unloaded(_ outcome: ProfileLoadOutcome) -> some View {
    if !outcome.notes.isEmpty {
      VStack(alignment: .leading, spacing: 8) {
        ForEach(Array(outcome.notes.enumerated()), id: \.offset) { _, text in
          note(text)
        }
        if outcome.canRetry {
          Button("Try again") { attempt += 1 }
            .brandBorderedButton()
            .controlSize(.small)
        }
      }
    }
  }

  private func note(_ text: String) -> some View {
    Text(text)
      .font(.subheadline)
      .foregroundStyle(.secondary)
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  private struct LoadKey: Hashable {
    let dive: UUID
    let recordings: [UUID]
    let attempt: Int
  }
}

#Preview {
  let dive = UUID()
  let recordings = DivePreviewData.content.profile?.recordings ?? []
  let routes = Dictionary(
    uniqueKeysWithValues: recordings.map {
      (
        "GET dive/\(dive.uuidString.lowercased())/recording/\($0.id.uuidString.lowercased())/profile",
        StubTransport.Response.json(ProfileChartPlot.previewJSON)
      )
    })
  DiveProfileChartView(diveUUID: dive, recordings: recordings, cylinderLabels: [1, 2])
    .padding()
    .environment(Session.stub(transport: StubTransport(routes: routes)))
}
