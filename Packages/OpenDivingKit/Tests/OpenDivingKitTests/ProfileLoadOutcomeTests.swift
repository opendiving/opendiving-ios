import Foundation
import OpenDivingKit
import Testing

struct ProfileLoadOutcomeTests {
  private func recording(_ position: Int, _ name: String)
    -> DiveDetailContent.Profile.ChartedRecording
  {
    DiveDetailContent.Profile.ChartedRecording(
      computer: ProfileComputer(
        id: UUID(uuidString: "00000000-0000-0000-0000-00000000000\(position)")!, name: name,
        initials: RecordingLabels.initials(name), position: position),
      start: 0, description: "")
  }

  private func profile() throws -> RecordingProfileRead {
    let json = """
      {"duration":60000,"depth":{"times":[0,30000,60000],"values":[0,1000,0]},
      "ceiling":null,"temperature":null,"pressures":[],"heart_rate":null,"ndl":null,"tts":null,
      "ppo2":null,"cns":null,"gradient_factor":null,"surface_gradient_factor":null,"events":[],
      "provenance":"file","dive_end_time":null}
      """
    return try APICoding.decoder().decode(RecordingProfileRead.self, from: Data(json.utf8))
  }

  private func outcome(
    _ recordings: [DiveDetailContent.Profile.ChartedRecording], _ loads: [UUID: ProfileLoad]
  ) -> ProfileLoadOutcome {
    ProfileLoadOutcome(recordings: recordings, loads: loads, units: .metric, cylinders: [])
  }

  @Test func theChartHoldsTheRecordingsThatLoadedAndANoteForEachThatDidNot() throws {
    let perdix = recording(0, "Perdix 3")
    let ocean = recording(1, "Suunto Ocean")
    let result = outcome(
      [perdix, ocean], [perdix.id: .loaded(try profile()), ocean.id: .failed("Server error")])
    #expect(result.chart?.computers == [perdix.computer])
    #expect(result.notes == ["Suunto Ocean: Server error"])
    #expect(result.canRetry)
  }

  @Test func aLoneRecordingsNoteIsNotLedByItsName() {
    let perdix = recording(0, "Perdix 3")
    let result = outcome([perdix], [perdix.id: .missing("No profile")])
    #expect(result.chart == nil)
    #expect(result.notes == ["No profile"])
  }

  @Test func onlyAFailureOtherThanAMissingProfileIsWorthAskingAgain() {
    let perdix = recording(0, "Perdix 3")
    let ocean = recording(1, "Suunto Ocean")
    let result = outcome([perdix, ocean], [perdix.id: .missing("No"), ocean.id: .missing("No")])
    #expect(!result.canRetry)
    #expect(result.notes == ["Perdix 3: No", "Suunto Ocean: No"])
  }

  @Test func aLoadUnderWayIsNeitherChartedNorNoted() {
    let perdix = recording(0, "Perdix 3")
    let result = outcome([perdix], [perdix.id: .loading])
    #expect(result.chart == nil)
    #expect(result.notes.isEmpty)
  }

  @Test func theNoSamplesNoteCountsTheRecordingsThatLoaded() throws {
    let perdix = recording(0, "Perdix 3")
    let ocean = recording(1, "Suunto Ocean")
    let one = "This recording's file recorded no samples to plot."
    #expect(outcome([perdix], [perdix.id: .loaded(try profile())]).noSamplesNote == one)
    #expect(
      outcome([perdix, ocean], [perdix.id: .loaded(try profile()), ocean.id: .failed("No")])
        .noSamplesNote == one)
    #expect(
      outcome(
        [perdix, ocean], [perdix.id: .loaded(try profile()), ocean.id: .loaded(try profile())]
      )
      .noSamplesNote == "These recordings' files recorded no samples to plot.")
  }
}
