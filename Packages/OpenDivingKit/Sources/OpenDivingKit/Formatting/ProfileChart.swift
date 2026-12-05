/// A dive's charted recordings as the chart draws them, on the time axis they share: every
/// series cut at its own recording's dive end, placed on that axis and converted to the
/// diver's units, each line's drawable runs, and the markers inside each recording's span.
/// Built once per load and unit system; ``layout(showing:)`` places a selection.
public struct ProfileChart: Hashable, Sendable {
  public var units: UnitPreferences
  /// The axis's span in milliseconds: to the latest recording's end, each ending where its
  /// read says the dive does, else at its own end.
  public var duration: Int
  /// The computers whose recordings are charted, the primary first.
  public var computers: [ProfileComputer]
  /// Every line with something to draw, in plot, legend and readout order: a channel at a
  /// time, each computer's lines of it in turn — depth, the ceiling, temperature, each
  /// cylinder's pressure, then the rows under the depth plot one by one.
  public var lines: [ProfileChartLine]
  /// The markers inside each recording's span, dropped rather than clamped past either end.
  public var events: [ProfileChartEvent]

  /// `cylinders` is each of the dive's mixtures' gas number in Tanks-card order, which a
  /// pressure line and a gas switch are named by; the server maps every recording's gas
  /// numbers onto the dive's.
  public init(recordings: [ProfileRecording], units: UnitPreferences, cylinders: [Int?]) {
    self.units = units
    computers = recordings.map(\.computer)

    func placed(
      _ channel: ProfileChannel, _ times: [Int], _ values: [Int], gasNumber: Int? = nil,
      in recording: ProfileRecording
    ) -> ChannelSeries? {
      let profile = recording.profile
      let cut = DiveProfileMath.cut(
        times: times, values: values, duration: profile.duration,
        diveEndTime: profile.diveEndTime)
      guard
        var series = DiveProfileMath.series(
          channel, times: cut.times, values: cut.values, units: units, gasNumber: gasNumber)
      else { return nil }
      series.times = series.times.map { $0 + recording.start }
      return series
    }
    func line(_ computer: Int, _ key: String, _ series: ChannelSeries, cylinder: String? = nil)
      -> ProfileChartLine
    {
      let channel = series.display.channel
      return ProfileChartLine(
        id: "\(computer)/\(key)", computer: computer,
        label: cylinder.map { channel.label + " (" + $0 + ")" } ?? channel.label,
        cylinder: cylinder, series: series,
        runs: DiveProfileMath.runs(times: series.times, channel: channel), ownDomain: nil)
    }

    let pressures = recordings.map { recording in
      recording.profile.pressures.compactMap {
        placed(.pressure, $0.times, $0.values, gasNumber: $0.gasNumber, in: recording)
      }
    }
    // Named wherever two cylinders are charted, by one computer or across two, so a row of
    // the readout is one cylinder whichever computer it is read from.
    let namesCylinders =
      pressures.contains { $0.count > 1 } || Set(pressures.joined().map(\.gasNumber)).count > 1

    var raw: [ProfileChartLine] = []
    var events: [ProfileChartEvent] = []
    var duration = 0
    for (index, recording) in recordings.enumerated() {
      let profile = recording.profile
      let own = DiveProfileMath.chartDuration(
        duration: profile.duration, diveEndTime: profile.diveEndTime)
      duration = Swift.max(duration, recording.start + own)

      let single: [(ProfileChannel, DiveProfileSeries?)] = [
        (.depth, profile.depth), (.ceiling, profile.ceiling), (.temperature, profile.temperature),
      ]
      for case (let channel, let wire?) in single {
        if let series = placed(channel, wire.times, wire.values, in: recording) {
          raw.append(line(index, channel.rawValue, series))
        }
      }
      for (cylinder, series) in pressures[index].enumerated() {
        let name =
          namesCylinders
          ? DiveProfileMath.cylinderName(gasNumber: series.gasNumber ?? 0, cylinders: cylinders)
          : nil
        raw.append(line(index, "pressure-\(cylinder)", series, cylinder: name))
      }
      let rowed: [ProfileChannel: DiveProfileSeries?] = [
        .heartRate: profile.heartRate, .ndl: profile.ndl, .tts: profile.tts, .ppo2: profile.ppo2,
        .cns: profile.cns,
        .surfaceGradientFactor: profile.surfaceGradientFactor,
        .gradientFactor: profile.gradientFactor,
      ]
      for axis in ProfileAxis.panels {
        for channel in axis.channels {
          if let wire = rowed[channel] ?? nil,
            let series = placed(channel, wire.times, wire.values, in: recording)
          {
            raw.append(line(index, channel.rawValue, series))
          }
        }
      }

      events += profile.events
        .filter { $0.time >= 0 && $0.time <= own }
        .map {
          ProfileChartEvent($0, cylinders: cylinders, computer: index, start: recording.start)
        }
    }
    self.duration = duration

    // Each scale on the depth plot is fixed over every computer's readings, whatever is shown,
    // so switching a computer's curve on or off moves nothing else.
    func lines(_ channel: ProfileChannel) -> [ProfileChartLine] {
      raw.filter { $0.channel == channel }
    }
    let vertical = ProfileAxis.depthDomain(
      depth: lines(.depth).flatMap(\.drawnValues), ceiling: lines(.ceiling).flatMap(\.drawnValues))
    let temperature = ProfileAxis.temperatureDomain(
      lines(.temperature).flatMap(\.series.values), units: units)
    let pressure = AxisDomain.nice(lines(.pressure).flatMap(\.series.values))
    for index in raw.indices {
      switch raw[index].channel {
      case .depth, .ceiling: raw[index].ownDomain = vertical
      case .temperature: raw[index].ownDomain = temperature
      case .pressure: raw[index].ownDomain = pressure
      default: break
      }
    }

    // A line with no drawable run — a ceiling of isolated samples — is not on the chart, so
    // it gets no cell, no axis, no readout row and no word in the summary either.
    let order = Dictionary(
      uniqueKeysWithValues: ProfileChannel.allCases.enumerated().map { ($1, $0) })
    self.lines = raw.enumerated()
      .filter { !$0.element.runs.segments.isEmpty }
      .sorted {
        (order[$0.element.channel] ?? 0, $0.offset) < (order[$1.element.channel] ?? 0, $1.offset)
      }
      .map(\.element)
    self.events = events
  }

  /// The channels some computer both carries and can draw.
  public var availableChannels: [ProfileChannel] {
    ProfileChannel.allCases.filter { channel in lines.contains { $0.channel == channel } }
  }

  /// False where no recording's file held a sample to plot.
  public var hasSamples: Bool { !lines.isEmpty }

  /// The series grid's rows: each channel some computer can draw, in legend order, with the
  /// markers after the depth plot's channels — whose baseline they stand on — wherever a
  /// computer logged one.
  public var seriesKinds: [ProfileSeries.Kind] {
    let channels = availableChannels
    let onPlot = channels.filter { !ProfileAxis.panels.contains($0.axis) }
    let onRows = channels.filter { ProfileAxis.panels.contains($0.axis) }
    return onPlot.map { .channel($0) } + (events.isEmpty ? [] : [.markers])
      + onRows.map { .channel($0) }
  }

  /// Every series `computer` recorded, in the grid's row order.
  public func series(of computer: ProfileComputer.ID) -> [ProfileSeries] {
    guard let index = computers.firstIndex(where: { $0.id == computer }) else { return [] }
    return seriesKinds.filter { kind in
      switch kind {
      case .channel(let channel):
        lines.contains { $0.computer == index && $0.channel == channel }
      case .markers:
        events.contains { $0.computer == index }
      }
    }.map { ProfileSeries(computer: computer, kind: $0) }
  }

  /// What the chart shows before the diver picks: everything the primary recorded, and from
  /// each other computer in turn only what none before it did — one curve per channel, each
  /// from the first computer that has it.
  public var defaultSeries: Set<ProfileSeries> {
    var shown: Set<ProfileSeries> = []
    var kinds: Set<ProfileSeries.Kind> = []
    for computer in computers {
      let recorded = series(of: computer.id)
      shown.formUnion(recorded.filter { !kinds.contains($0.kind) })
      kinds.formUnion(recorded.map(\.kind))
    }
    return shown
  }

  /// `shown` with every series of `computer` switched off where all of them are on, and on
  /// otherwise: the grid's column heading.
  public func toggling(computer: ProfileComputer.ID, in shown: Set<ProfileSeries>)
    -> Set<ProfileSeries>
  {
    let recorded = Set(series(of: computer))
    return recorded.isSubset(of: shown) ? shown.subtracting(recorded) : shown.union(recorded)
  }

  /// The elapsed-time gridlines for `window` on a plot `plotWidth` points wide, each with its
  /// `M:SS` label: at most six, and fewer where 44 points a label do not fit.
  public func timeTicks(plotWidth: Double, window: ProfileTimeWindow) -> [ProfileAxisLabel] {
    let target = Swift.min(
      DiveProfileMath.elapsedTickTarget,
      AxisDomain.labelCapacity(plotWidth, spacing: Self.elapsedLabelSpacing))
    return DiveProfileMath.elapsedTicks(from: window.start, to: window.end, target: target).map {
      ProfileAxisLabel(
        position: Double($0), text: DiveProfileMath.formatElapsed(milliseconds: Double($0)))
    }
  }

  /// The chart with the series in `shown` switched on: where each scale goes, each shown
  /// line's domain, the rows under the depth plot and the markers.
  public func layout(showing shown: Set<ProfileSeries>) -> ProfileChartLayout {
    ProfileChartLayout(chart: self, showing: shown)
  }

  /// What `series` reads at `at`, shown or hidden: a value for each of its lines from the
  /// nearest drawn sample in reach, as ``ProfileChartLayout/readouts(at:)`` quotes them, or its
  /// computer's marker nearest within `eventReach` milliseconds. Nil where the computer did not
  /// record it.
  public func reading(of series: ProfileSeries, at: Double?, eventReach: Double)
    -> ProfileSeriesReading?
  {
    guard let computer = computers.firstIndex(where: { $0.id == series.computer }) else {
      return nil
    }
    switch series.kind {
    case .channel(let channel):
      let recorded = lines.filter { $0.computer == computer && $0.channel == channel }
      guard !recorded.isEmpty else { return nil }
      return .values(
        recorded.map { line in
          ProfileSeriesReading.Value(
            id: line.id, cylinder: line.cylinder,
            text: at.flatMap(line.drawnSampleIndex(at:)).map {
              line.series.display.format(line.series.values[$0])
            })
        })
    case .markers:
      let own = events.filter { $0.computer == computer }
      guard !own.isEmpty else { return nil }
      return .marker(at.flatMap { ProfileChartEvent.nearest(in: own, to: $0, within: eventReach) })
    }
  }

  static let elapsedLabelSpacing = 44.0
}

/// One curve: a channel, or one cylinder of tank pressure.
public struct ProfileChartLine: Hashable, Sendable, Identifiable {
  public var id: String
  /// Which of the chart's ``ProfileChart/computers`` recorded it.
  public var computer: Int
  /// `Tank pressure (tank 2)` on a dive with two cylinders, the channel's own label
  /// otherwise.
  public var label: String
  /// `tank 2`, where the label names a cylinder.
  public var cylinder: String?
  public var series: ChannelSeries
  public var runs: ProfileRuns
  /// The domain a depth-plot line is scaled against, fixed whatever else is shown; nil for
  /// a line on a row under it, whose row is fitted to the channels shown on it.
  var ownDomain: AxisDomain?

  public var channel: ProfileChannel { series.display.channel }

  /// The readings that reached the picture. Everything that takes an extreme reads these,
  /// so a sample dropped from an undrawable run cannot stretch an axis or a summary.
  public var drawnValues: [Double] {
    runs.drawn.sorted().map { series.values[$0] }
  }

  /// The nearest drawn sample in reach of `at` — never an interpolation — or nil where the
  /// line recorded nothing near enough.
  func drawnSampleIndex(at: Double) -> Int? {
    DiveProfileMath.drawnSampleIndex(
      series.times, at: at, tolerance: runs.readoutTolerance, drawn: runs.drawn)
  }
}

/// A marker: where it is, what it says, and how it is drawn.
public struct ProfileChartEvent: Hashable, Sendable {
  public enum Glyph: Hashable, Sendable {
    /// A gas switch.
    case diamond
    /// A stop, prescribed or broken.
    case triangle
    /// Everything else, an unknown or absent type included.
    case circle
  }

  /// On the dive's shared axis.
  public var time: Int
  /// Which of the chart's ``ProfileChart/computers`` logged it.
  public var computer: Int
  public var text: String
  public var glyph: Glyph
  /// A gas switch joins to a pressure curve and is drawn in the cylinders' colour; no other
  /// marker joins to anything.
  public var joinsPressure: Bool

  /// `start` places the recording's own time on the dive's axis; the text reads the own time,
  /// which tells the gas the dive started on from a switch.
  init(_ event: DiveProfileEvent, cylinders: [Int?], computer: Int, start: Int) {
    time = event.time + start
    self.computer = computer
    text = DiveProfileMath.describeEvent(
      time: event.time, type: event.type, gasNumber: event.gasNumber, label: event.label,
      cylinders: cylinders)
    let kind = event.type.flatMap(ProfileEventKind.init(rawValue:))
    joinsPressure = kind == .gasSwitch
    switch kind {
    case .gasSwitch: glyph = .diamond
    case .deepStop, .safetyStop, .safetyStopMandatory, .safetyStopViolation, .deepStopViolation:
      glyph = .triangle
    default: glyph = .circle
    }
  }

  /// The marker of `events` nearest `at` within `tolerance` milliseconds, a tie going to the
  /// earlier, compared on time rather than on list order.
  static func nearest(in events: [Self], to at: Double, within tolerance: Double) -> Self? {
    var best: Self?
    var bestDelta = Double.infinity
    for event in events {
      let delta = abs(Double(event.time) - at)
      guard delta <= tolerance else { continue }
      if best == nil || delta < bestDelta || (delta == bestDelta && event.time < best!.time) {
        best = event
        bestDelta = delta
      }
    }
    return best
  }
}

/// A label on an axis: where along it, and the Kit's string for it, drawn verbatim.
public struct ProfileAxisLabel: Hashable, Sendable {
  /// A value on the time axis in milliseconds, or a distance down a band from 0 at its top
  /// to 1 at its bottom.
  public var position: Double
  public var text: String
  /// A second scale's number at the same height, drawn under ``text``.
  public var under: String?

  public init(position: Double, text: String, under: String? = nil) {
    self.position = position
    self.text = text
    self.under = under
  }
}

/// A point of a line, on the time axis and down its band.
public struct ProfilePoint: Hashable, Sendable {
  public var time: Double
  /// 0 at the band's top edge, 1 at its bottom.
  public var offset: Double
}
