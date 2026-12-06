import Foundation

/// A dive's charted recordings as their loads left them: the chart of those that loaded, and a
/// note for each that did not.
public struct ProfileLoadOutcome: Hashable, Sendable {
  /// The recordings that loaded, on the shared axis; nil when none did.
  public var chart: ProfileChart?
  /// What became of each recording that did not load, led by its computer's name where the
  /// dive has more than one.
  public var notes: [String]
  /// Whether asking again could bring one of them back: one failed other than as a 404.
  public var canRetry: Bool
  /// Said in place of the plot where what loaded held no sample to plot.
  public var noSamplesNote: String

  /// `cylinders` names pressure lines and gas switches as ``ProfileChart`` takes them.
  public init(
    recordings: [DiveDetailContent.Profile.ChartedRecording], loads: [UUID: ProfileLoad],
    units: UnitPreferences, cylinders: [Int?]
  ) {
    let loaded = recordings.compactMap { recording -> ProfileRecording? in
      guard case .loaded(let profile) = loads[recording.id] else { return nil }
      return ProfileRecording(
        computer: recording.computer, start: recording.start, profile: profile)
    }
    chart =
      loaded.isEmpty ? nil : ProfileChart(recordings: loaded, units: units, cylinders: cylinders)

    var notes: [String] = []
    var canRetry = false
    for recording in recordings {
      let message: String
      switch loads[recording.id] {
      case .missing(let missing): message = missing
      case .failed(let failed):
        message = failed
        canRetry = true
      default: continue
      }
      notes.append(recordings.count > 1 ? recording.computer.name + ": " + message : message)
    }
    self.notes = notes
    self.canRetry = canRetry
    noSamplesNote =
      recordings.count == 1
      ? "This recording's file recorded no samples to plot."
      : "These recordings' files recorded no samples to plot."
  }
}
