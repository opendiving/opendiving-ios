import Foundation
import OpenDivingKit
import Testing

/// The chart's data preparation, against the semantics of `dive-profile-chart.tsx` and
/// `dive-profile.ts` at `opendiving-web` `50c8ce78`. Profiles are built as the API serves
/// them: milliseconds and the wire's integers.
struct ProfileChartTests {
  // MARK: Building a profile

  private struct Series {
    var times: [Int]
    var values: [Int]
    var json: String { #"{"times":\#(times),"values":\#(values)}"# }
  }

  private func profile(
    duration: Int = 60_000, diveEnd: Int? = nil, depth: Series? = nil, ceiling: Series? = nil,
    temperature: Series? = nil, pressures: [(Int, Series)] = [], heartRate: Series? = nil,
    ndl: Series? = nil,
    tts: Series? = nil, ppo2: Series? = nil, cns: Series? = nil,
    gradientFactor: Series? = nil, surfaceGradientFactor: Series? = nil,
    events: [String] = []
  ) throws -> RecordingProfileRead {
    func field(_ name: String, _ series: Series?) -> String {
      "\"\(name)\":\(series?.json ?? "null")"
    }
    let cylinders = pressures.map { number, series in
      #"{"times":\#(series.times),"values":\#(series.values),"gas_number":\#(number)}"#
    }
    let fields = [
      "\"duration\":\(duration)",
      field("depth", depth), field("ceiling", ceiling), field("temperature", temperature),
      "\"pressures\":[\(cylinders.joined(separator: ","))]", field("heart_rate", heartRate),
      field("ndl", ndl), field("tts", tts), field("ppo2", ppo2), field("cns", cns),
      field("gradient_factor", gradientFactor),
      field("surface_gradient_factor", surfaceGradientFactor),
      "\"events\":[\(events.joined(separator: ","))]",
      "\"provenance\":\"file\"",
      "\"dive_end_time\":\(diveEnd.map(String.init) ?? "null")",
    ]
    return try APICoding.decoder().decode(
      RecordingProfileRead.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
  }

  private let tenSeconds = [0, 10_000, 20_000, 30_000, 40_000, 50_000, 60_000]

  private func chart(
    _ profile: RecordingProfileRead, units: UnitPreferences = .metric, cylinders: [Int?] = []
  ) -> ProfileChart {
    ProfileChart(
      recordings: [ProfileRecording(computer: computer(0), start: 0, profile: profile)],
      units: units, cylinders: cylinders)
  }

  private func computer(_ position: Int, _ name: String = "Perdix 3") -> ProfileComputer {
    ProfileComputer(
      id: UUID(uuidString: "00000000-0000-0000-0000-00000000000\(position)")!, name: name,
      initials: RecordingLabels.initials(name), position: position)
  }

  // MARK: The cut at the dive's end — `dive-profile.ts:666-701`

  @Test func everySeriesEndsAtTheDivesEnd() throws {
    let built = chart(
      try profile(
        duration: 60_000, diveEnd: 30_000,
        depth: Series(times: tenSeconds, values: [0, 500, 1000, 200, 0, 0, 0]),
        temperature: Series(times: tenSeconds, values: [2700, 2650, 2600, 2650, 2700, 2900, 3100]),
        pressures: [
          (1, Series(times: tenSeconds, values: [2000, 1900, 1800, 1700, 1600, 1600, 1600]))
        ],
        events: [#"{"time":50000,"type":"bookmark","gas_number":null,"label":null}"#]))

    #expect(built.duration == 30_000)
    for line in built.lines {
      #expect(line.series.times == [0, 10_000, 20_000, 30_000], "\(line.id)")
    }
    // The surface stretch is out of temperature's scale as well as off the plot.
    let temperature = try #require(built.lines.first { $0.channel == .temperature })
    #expect(temperature.series.values.max() == 27)
    // Markers past the end are dropped, not clamped.
    #expect(built.events.isEmpty)
  }

  @Test func aProfileWithNoEndIsWhole() throws {
    let built = chart(
      try profile(
        duration: 60_000, depth: Series(times: tenSeconds, values: [0, 1, 2, 3, 4, 5, 6])))
    #expect(built.duration == 60_000)
    #expect(built.lines.first?.series.times == tenSeconds)
  }

  // MARK: Lines — `dive-profile-chart.tsx:445-620`

  @Test func linesComeInPlotOrderWithTheirOwnScales() throws {
    let built = chart(
      try profile(
        depth: Series(times: tenSeconds, values: [0, 1520, 3010, 2000, 1000, 450, 0]),
        ceiling: Series(times: [20_000, 30_000], values: [300, 300]),
        temperature: Series(times: tenSeconds, values: [2719, 2701, 2650, 2690, 2700, 2700, 2700]),
        pressures: [
          (1, Series(times: tenSeconds, values: [2000, 1900, 1800, 1700, 1600, 1500, 1400])),
          (2, Series(times: [20_000, 30_000, 40_000], values: [2000, 1950, 1900])),
        ],
        heartRate: Series(times: tenSeconds, values: [72, 80, 88, 86, 84, 78, 74]),
        ndl: Series(times: tenSeconds, values: [5940, 3000, 600, 300, 600, 3000, 5940]),
        tts: Series(times: tenSeconds, values: [0, 60, 420, 300, 120, 60, 0]),
        cns: Series(times: tenSeconds, values: [80, 85, 90, 92, 93, 94, 95]),
        gradientFactor: Series(times: tenSeconds, values: [0, 10, 20, 30, 40, 30, 20]),
        surfaceGradientFactor: Series(times: tenSeconds, values: [0, 5, 10, 15, 20, 15, 10])),
      cylinders: [1, 2])

    #expect(
      built.lines.map(\.id) == [
        "0/depth", "0/ceiling", "0/temperature", "0/pressure-0", "0/pressure-1", "0/heart_rate",
        "0/ndl", "0/tts", "0/cns", "0/surface_gradient_factor", "0/gradient_factor",
      ])
    #expect(
      built.lines.map(\.label)[3...4] == ["Tank pressure (tank 1)", "Tank pressure (tank 2)"])
    #expect(
      built.availableChannels == [
        .depth, .ceiling, .temperature, .pressure, .heartRate, .ndl, .tts, .cns,
        .surfaceGradientFactor, .gradientFactor,
      ])
  }

  /// One cylinder is named by the channel alone; without the dive's cylinders, two are
  /// `gas N` — `dive-profile-chart.tsx:562-565`, `dive-profile.ts:843-853`.
  @Test func pressureIsNamedOnlyWhenThereAreTwo() throws {
    let one = chart(
      try profile(pressures: [(3, Series(times: tenSeconds, values: [1, 2, 3, 4, 5, 6, 7]))]))
    #expect(one.lines.map(\.label) == ["Tank pressure"])

    let two = chart(
      try profile(pressures: [
        (0, Series(times: tenSeconds, values: [1, 2, 3, 4, 5, 6, 7])),
        (1, Series(times: tenSeconds, values: [1, 2, 3, 4, 5, 6, 7])),
      ]))
    #expect(two.lines.map(\.label) == ["Tank pressure (gas 0)", "Tank pressure (gas 1)"])
  }

  /// `dive-profile-chart.tsx:607-619`: a ceiling of isolated samples draws nothing, so it
  /// is not a line, and is offered no toggle.
  @Test func aLineWithNothingDrawableIsNotOnTheChart() throws {
    let built = chart(
      try profile(
        depth: Series(times: tenSeconds, values: [0, 1, 2, 3, 4, 5, 6]),
        ceiling: Series(times: [10_000, 50_000], values: [300, 900])))
    #expect(built.availableChannels == [.depth])
  }

  /// `dive-profile-chart.tsx:290-310`: the depth axis is fitted to what was drawn, so a
  /// dropped ceiling sample cannot stretch it.
  @Test func theDepthAxisReadsOnlyDrawnSamples() throws {
    let built = chart(
      try profile(
        duration: 2_100_000,
        depth: Series(times: [0, 600_000, 1_200_000, 2_000_000], values: [0, 400, 400, 0]),
        ceiling: Series(
          times: [600_000, 610_000, 620_000, 2_000_000], values: [300, 300, 300, 900])))
    let layout = built.layout(hiding: [])
    #expect(layout.plotted(.depth)?.domain == AxisDomain(min: 0, max: 4, step: 1))
  }

  @Test func spuriousZerosAreNotDrawn() throws {
    let built = chart(
      try profile(ndl: Series(times: tenSeconds, values: [6000, 6000, 0, 0, 3000, 600, 0])))
    let ndl = try #require(built.lines.first)
    #expect(ndl.series.values == [100, 100, 50, 10, 0])
  }

  @Test func aProfileWithNoSamplesHasNothingToPlot() throws {
    #expect(!chart(try profile()).hasSamples)
    #expect(!chart(try profile(depth: Series(times: [], values: []))).hasSamples)
  }

  // MARK: Placement — `dive-profile.ts:473-543`, `dive-profile.test.ts:1291-1420`

  private static let everySelection: [Set<ProfileChannel>] =
    (0..<(1 << ProfileChannel.allCases.count)).map { mask in
      Set(
        ProfileChannel.allCases.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element))
    }

  @Test func everySelectionLabelsTheDepthPlotsEdges() {
    for shown in Self.everySelection {
      let placement = ProfileScalePlacement(shown: shown)
      let scales = Set(
        shown.filter { [.depth, .ceiling, .temperature, .pressure].contains($0) }
          .map { $0 == .ceiling ? ProfileChannel.depth : $0 }
      ).count
      #expect((placement.left != nil) == (scales > 0))
      #expect((placement.right != nil) == (scales > 1))
      #expect((placement.underRight != nil) == (scales > 2))
      let named = [placement.left, placement.right, placement.underRight].compactMap { $0 }
      #expect(Set(named).count == named.count)

      for channel in shown {
        let housed =
          channel == placement.left || channel == placement.right || channel == .ceiling
          || channel == .pressure || placement.panels.contains(channel.axis)
        #expect(housed, "\(channel) in \(shown)")
      }
      for axis in placement.panels {
        #expect(shown.contains { $0.axis == axis })
      }
    }
  }

  @Test func scalesKeepTheirSides() {
    let depthAndTemperature = ProfileScalePlacement(shown: [.depth, .temperature])
    #expect(depthAndTemperature.left == .depth && depthAndTemperature.right == .temperature)
    let ceilingAndTemperature = ProfileScalePlacement(shown: [.ceiling, .temperature])
    #expect(ceilingAndTemperature.left == .ceiling && ceilingAndTemperature.right == .temperature)
    #expect(ProfileScalePlacement(shown: [.depth, .pressure]).right == .pressure)
    #expect(ProfileScalePlacement(shown: [.temperature, .pressure]).left == .pressure)
    let three = ProfileScalePlacement(shown: [.depth, .temperature, .pressure])
    #expect(three.left == .depth && three.right == .temperature && three.underRight == .pressure)
    let lone = ProfileScalePlacement(shown: [.temperature])
    #expect(lone.left == .temperature && lone.right == nil)
  }

  @Test func panelRowsStackInOneOrder() {
    let decoOnly = ProfileScalePlacement(shown: [.ndl, .cns])
    #expect(decoOnly.left == nil && decoOnly.right == nil && decoOnly.underRight == nil)
    #expect(decoOnly.panels == [.noDeco, .percent])
    #expect(
      ProfileScalePlacement(shown: [.cns, .ppo2, .tts, .ndl, .heartRate]).panels
        == [.heartRate, .noDeco, .timeToSurface, .ppo2, .percent])
    #expect(ProfileScalePlacement(shown: [.depth, .ceiling]).panels.isEmpty)
  }

  // MARK: Layout — `dive-profile-chart.tsx:722-815`

  private func decoProfile() throws -> RecordingProfileRead {
    try profile(
      depth: Series(times: tenSeconds, values: [0, 1000, 4590, 4000, 2000, 600, 0]),
      temperature: Series(times: tenSeconds, values: [2400, 2300, 2200, 2200, 2250, 2300, 2400]),
      pressures: [
        (1, Series(times: tenSeconds, values: [2100, 1900, 1600, 1300, 1000, 800, 600]))
      ],
      ndl: Series(times: tenSeconds, values: [5940, 2400, 0, 0, 0, 600, 5940]),
      tts: Series(times: tenSeconds, values: [0, 0, 600, 900, 480, 120, 0]),
      ppo2: Series(times: tenSeconds, values: [21, 42, 117, 105, 63, 33, 21]),
      cns: Series(times: tenSeconds, values: [0, 20, 60, 100, 140, 150, 152]),
      gradientFactor: Series(times: tenSeconds, values: [0, 10, 40, 14_060, 60, 40, 20]),
      surfaceGradientFactor: Series(times: tenSeconds, values: [0, 20, 80, 121, 90, 60, 30]))
  }

  @Test func ndlAndTtsTakeARowEach() throws {
    let layout = chart(try decoProfile()).layout(hiding: [])
    #expect(layout.placement.panels == [.noDeco, .timeToSurface, .ppo2, .percent])
    #expect(layout.panelRows.map(\.top) == ["100", "15", "1.2", "200%"])
    #expect(layout.panelRows.map(\.bottom) == ["0", "0", "0.2", "0"])
    #expect(layout.plotted(.ndl)?.panelIndex == 0)
    #expect(layout.plotted(.tts)?.panelIndex == 1)
    #expect(layout.plotted(.depth)?.panelIndex == nil)
  }

  /// The owner's `gf99` fault: the percent row stops at 200 % while the readout quotes the
  /// device's figure, and the curve is drawn leaving the row.
  @Test func thePercentRowStopsAt200AndTheReadingDoesNot() throws {
    let layout = chart(try decoProfile()).layout(hiding: [])
    let gradient = try #require(layout.plotted(.gradientFactor))
    #expect(gradient.domain == AxisDomain(min: 0, max: 200, step: 50))

    let readout = try #require(layout.readouts(at: 30_000).first { $0.channel == .gradientFactor })
    #expect(readout.sample?.text == "14060%")
    #expect(readout.sample?.offScale == true)

    // The run climbs out through the top rule and comes back in: two pieces, each ending or
    // starting on the edge, nothing drawn above it.
    let paths = gradient.paths
    #expect(paths.count == 2)
    #expect(paths.allSatisfy { $0.allSatisfy { (0...1).contains($0.offset) } })
    #expect(paths[0].last?.offset == 0)
    #expect(paths[1].first?.offset == 0)
  }

  /// One reading a second, 57 to 107 bpm, then a 40 s dropout, beside a CNS row.
  private func heartRateProfile() throws -> RecordingProfileRead {
    let seconds =
      Array(stride(from: 0, through: 20_000, by: 1_000))
      + Array(stride(from: 60_000, through: 80_000, by: 1_000))
    return try profile(
      duration: 80_000,
      depth: Series(times: [0, 20_000, 40_000, 60_000, 80_000], values: [0, 1500, 3000, 1500, 0]),
      heartRate: Series(times: seconds, values: seconds.map { 57 + $0 / 1_600 }),
      cns: Series(times: [0, 40_000, 80_000], values: [0, 60, 95]))
  }

  /// `dive-profile.ts`'s `PANEL_AXES` and `AXIS_BOUND`: the heart-rate row is the first under
  /// the depth plot, its scale the readings' nice span with nothing above them setting it.
  @Test func heartRateTakesTheFirstRowFittedToItsReadings() throws {
    let built = chart(try heartRateProfile())
    let layout = built.layout(hiding: [])
    #expect(layout.placement.panels == [.heartRate, .percent])
    #expect(layout.plotted(.heartRate)?.panelIndex == 0)
    #expect(layout.plotted(.heartRate)?.domain == AxisDomain(min: 50, max: 110, step: 10))
    #expect(layout.panelRows.map(\.top) == ["110", "10%"])
    #expect(layout.panelRows.map(\.bottom) == ["50", "0"])

    // Toggled off, its row goes and the CNS row keeps its scale.
    let without = built.layout(hiding: [.heartRate])
    #expect(without.placement.panels == [.percent])
    #expect(without.plotted(.cns)?.domain == layout.plotted(.cns)?.domain)
  }

  /// A hover 0.4 s from a reading at one-second cadence quotes it; one in the dropout quotes
  /// a dash.
  @Test func theHeartRateReadoutQuotesTheNearestBeatOrADash() throws {
    let layout = chart(try heartRateProfile()).layout(hiding: [])
    func heartRate(at time: Double) -> ProfileReadout? {
      layout.readouts(at: time).first { $0.channel == .heartRate }
    }
    #expect(heartRate(at: 16_400)?.sample?.text == "67 bpm")
    #expect(heartRate(at: 40_000)?.sample == nil)
    #expect(heartRate(at: 40_000)?.panelIndex == 0)
  }

  /// A hidden gradient factor does not set the row a CNS is shown on —
  /// `dive-profile-chart.tsx:737-768`.
  @Test func aRowIsFittedToTheChannelsShownOnIt() throws {
    let built = chart(try decoProfile())
    let cnsAlone = built.layout(hiding: [.gradientFactor, .surfaceGradientFactor])
    #expect(cnsAlone.plotted(.cns)?.domain == AxisDomain.nice([0, 2, 6, 10, 14, 15, 15.2]))
  }

  @Test func pressureIsNumberedUnderTemperature() throws {
    let layout = chart(try decoProfile()).layout(hiding: [])
    #expect(layout.placement.underRight == .pressure)
    let temperature = try #require(layout.plotted(.temperature)).domain
    let pressure = try #require(layout.plotted(.pressure)).domain
    #expect(pressure.stepCount == temperature.stepCount)
    let labels = layout.rightLabels
    #expect(labels.count == temperature.ticks.count)
    #expect(labels.allSatisfy { $0.under != nil })
    #expect(labels.map(\.text) == temperature.ticks.map(NumberText.plain))
  }

  @Test func withoutTemperaturePressureTakesTheRightEdge() throws {
    let layout = chart(try decoProfile()).layout(hiding: [.temperature])
    #expect(layout.placement.right == .pressure)
    #expect(
      layout.plotted(.pressure)?.domain == AxisDomain.nice([210, 190, 160, 130, 100, 80, 60]))
    #expect(layout.rightLabels.allSatisfy { $0.under == nil })
  }

  @Test func theDepthAxisIsInvertedAndReadsInTheDiversUnits() throws {
    let layout = chart(try decoProfile(), units: .imperial).layout(hiding: [])
    let depth = try #require(layout.plotted(.depth))
    #expect(depth.offset(depth.domain.min) == 0)
    #expect(depth.offset(depth.domain.max) == 1)
    #expect(layout.leftLabels.first?.text == "0")
    #expect(layout.leftLabels.first?.position == 0)
    #expect(depth.domain.max >= 45.9 / UnitFormat.metersPerFoot)
  }

  // MARK: Readouts — `dive-profile-chart.tsx:916-967`, `dive-profile.ts:1055-1169`

  @Test func everyVisibleLineKeepsItsRowWithADash() throws {
    let built = chart(
      try profile(
        duration: 700_000,
        depth: Series(
          times: [0, 10_000, 20_000, 620_000, 630_000, 640_000],
          values: [0, 1000, 1200, 1200, 600, 0]),
        temperature: Series(times: [0, 10_000, 20_000, 30_000], values: [2163, 2160, 2150, 2140])))
    let layout = built.layout(hiding: [])

    let inTheGap = layout.readouts(at: 300_000)
    #expect(inTheGap.map(\.label) == ["Depth", "Temperature"])
    #expect(inTheGap.allSatisfy { $0.sample == nil })

    let early = layout.readouts(at: 1_000)
    #expect(early.map { $0.sample?.text } == ["0.0 m", "21.63°C"])

    #expect(layout.readouts(at: nil).allSatisfy { $0.sample == nil })
  }

  @Test func readoutsQuoteTheRecordingsGrain() throws {
    let tenths = chart(
      try profile(
        temperature: Series(times: tenSeconds, values: [2160, 2150, 2140, 2130, 2120, 2110, 2100])))
    #expect(tenths.layout(hiding: []).readouts(at: 0).first?.sample?.text == "21.6°C")
    let pressure = chart(
      try profile(pressures: [
        (1, Series(times: tenSeconds, values: [380, 380, 380, 380, 380, 380, 380]))
      ]))
    #expect(pressure.layout(hiding: []).readouts(at: 0).first?.sample?.text == "38 bar")
    let depth = chart(
      try profile(
        depth: Series(times: tenSeconds, values: [1830, 1830, 1830, 1830, 1830, 1830, 1830])))
    #expect(depth.layout(hiding: []).readouts(at: 0).first?.sample?.text == "18.3 m")
  }

  @Test func aHiddenLineHasNoReadout() throws {
    let layout = chart(try decoProfile()).layout(hiding: [.temperature, .ndl])
    let channels = Set(layout.readouts(at: 0).map(\.channel))
    #expect(!channels.contains(.temperature) && !channels.contains(.ndl))
    #expect(channels.contains(.depth))
  }

  @Test func nearestSampleIndexMatchesTheWeb() {
    let times = [0, 10_000, 20_000, 30_000, 40_000]
    #expect(DiveProfileMath.nearestSampleIndex(times, at: 20_000) == 2)
    #expect(DiveProfileMath.nearestSampleIndex(times, at: 15_000) == 1)
    #expect(DiveProfileMath.nearestSampleIndex(times, at: 15_001) == 2)
    #expect(DiveProfileMath.nearestSampleIndex(times, at: -100_000) == 0)
    #expect(DiveProfileMath.nearestSampleIndex(times, at: 10_000_000) == 4)
    #expect(DiveProfileMath.nearestSampleIndex([], at: 10_000) == nil)
    let irregular = [0, 3_000, 47_000, 48_000, 900_000]
    #expect(DiveProfileMath.nearestSampleIndex(irregular, at: 400_000) == 3)
    #expect(DiveProfileMath.nearestSampleIndex(irregular, at: 500_000) == 4)
  }

  @Test func drawnSampleIndexSkipsAnUndrawnNeighbour() {
    let times = [1_000_000, 1_010_000, 1_020_000, 1_060_000]
    let drawn: Set = [0, 1, 2]
    #expect(
      DiveProfileMath.drawnSampleIndex(times, at: 1_045_000, tolerance: 30_000, drawn: drawn) == 2)
    #expect(
      DiveProfileMath.drawnSampleIndex(times, at: 1_080_000, tolerance: 30_000, drawn: drawn) == nil
    )
    let wide = [0, 100_000, 200_000]
    #expect(DiveProfileMath.drawnSampleIndex(wide, at: 190_000, tolerance: 30_000, drawn: [2]) == 2)
    #expect(
      DiveProfileMath.drawnSampleIndex(wide, at: 110_000, tolerance: 30_000, drawn: [0]) == nil)
    #expect(DiveProfileMath.drawnSampleIndex([], at: 10_000, tolerance: 30_000, drawn: []) == nil)
  }

  // MARK: Markers — `dive-profile-chart.tsx:419-439`, `:1473-1558`, `dive-profile.ts:875-992`

  private func marker(_ time: Int, _ type: String?, gas: Int? = nil, label: String? = nil) -> String
  {
    let type = type.map { "\"\($0)\"" } ?? "null"
    let gas = gas.map(String.init) ?? "null"
    let label = label.map { "\"\($0)\"" } ?? "null"
    return #"{"time":\#(time),"type":\#(type),"gas_number":\#(gas),"label":\#(label)}"#
  }

  @Test func markersAreClippedToTheAxisAndDescribed() throws {
    let built = chart(
      try profile(
        duration: 600_000,
        depth: Series(times: [0, 300_000, 600_000], values: [0, 1000, 0]),
        events: [
          marker(-1, "bookmark"), marker(5_000, "gas_switch", gas: 0),
          marker(30_000, "gas_switch", gas: 1), marker(31_000, "gas_switch", gas: 1),
          marker(200_000, "safety_stop_violation"), marker(250_000, nil, label: "  "),
          marker(260_000, "something_new", label: "Low battery"), marker(600_001, "bookmark"),
        ]),
      cylinders: [0, 1])

    #expect(
      built.events.map(\.text) == [
        "Dive started", "Dive started", "Gas switch to tank 2", "Safety stop broken",
        "Device event", "Low battery",
      ])
    #expect(
      built.events.map(\.glyph) == [.diamond, .diamond, .diamond, .triangle, .circle, .circle])
    #expect(built.events.map(\.joinsPressure) == [true, true, true, false, false, false])
  }

  @Test func theNearestMarkerIsFoundWithinReach() throws {
    let built = chart(
      try profile(
        duration: 3_000_000,
        depth: Series(times: [0, 3_000_000], values: [0, 0]),
        events: [
          marker(0, "gas_switch", gas: 0), marker(497_000, nil, label: "NoDecoTime"),
          marker(2_075_000, "gas_switch", gas: 1),
        ]))
    #expect(built.layout(hiding: []).event(near: 480_000, within: 40_000)?.text == "NoDecoTime")
    #expect(built.layout(hiding: []).event(near: 1_280_000, within: 40_000) == nil)
    #expect(built.layout(hiding: []).event(near: 300_000, within: 600_000)?.time == 497_000)
    #expect(built.layout(hiding: []).event(near: 200_000, within: 600_000)?.time == 0)
  }

  @Test func aTieGoesToTheEarlierMarker() throws {
    let built = chart(
      try profile(
        duration: 300_000, depth: Series(times: [0, 300_000], values: [0, 0]),
        events: [marker(200_000, "bookmark"), marker(100_000, "bookmark")]))
    #expect(built.layout(hiding: []).event(near: 150_000, within: 60_000)?.time == 100_000)
  }

  // MARK: Time axis and summary

  @Test func timeTicksThinOnANarrowPlot() throws {
    let built = chart(
      try profile(duration: 3_600_000, depth: Series(times: [0, 3_600_000], values: [0, 0])))
    let whole = ProfileTimeWindow(duration: built.duration)
    #expect(
      built.timeTicks(plotWidth: 600, window: whole).map(\.text) == [
        "0:00", "10:00", "20:00", "30:00", "40:00", "50:00", "60:00",
      ])
    #expect(
      built.timeTicks(plotWidth: 140, window: whole).map(\.text) == ["0:00", "30:00", "60:00"])
  }

  private func depthLine(_ values: [Int], every step: Int) throws -> ProfilePlottedLine {
    let times = values.indices.map { $0 * step }
    let built = chart(
      try profile(duration: times.last!, depth: Series(times: times, values: values)))
    return try #require(built.layout(hiding: []).plotted(.depth))
  }

  @Test func aSparseLineDrawsEverySample() throws {
    let line = try depthLine(
      Array(repeating: 0, count: 50).enumerated().map { $0.offset * 10 }, every: 10_000)
    let whole = ProfileTimeWindow(duration: line.line.series.times.last!)
    #expect(line.paths(in: whole, plotWidth: 300) == line.paths)
  }

  @Test func aDenseLineThinsToThePlotAndKeepsItsPeak() throws {
    var values = (0..<3600).map { 1000 + $0 % 7 }
    values[1234] = 4000
    let line = try depthLine(values, every: 1000)
    let whole = ProfileTimeWindow(duration: line.line.series.times.last!)
    let drawn = try #require(line.paths(in: whole, plotWidth: 300).first)
    #expect(drawn.count <= 600)
    #expect(drawn.first == line.paths[0].first)
    #expect(drawn.last == line.paths[0].last)
    #expect(drawn.contains { $0.time == 1_234_000 })
    #expect(zip(drawn, drawn.dropFirst()).allSatisfy { $0.time < $1.time })
  }

  @Test func theWindowDrawsItsSamplesAndOneEachSide() throws {
    let line = try depthLine(Array(repeating: 1000, count: 100), every: 10_000)
    let duration = line.line.series.times.last!
    let window = ProfileTimeWindow(duration: duration)
      .scaled(by: 10, from: 0.5, to: 0.5, duration: duration)
    let drawn = try #require(line.paths(in: window, plotWidth: 3000).first)
    #expect(drawn.first!.time < Double(window.start))
    #expect(drawn.last!.time > Double(window.end))
    #expect(drawn.count == 12)
  }

  @Test func aWindowBetweenTwoSamplesStillDrawsTheLineAcrossIt() throws {
    let line = try depthLine([1000, 1000], every: 600_000)
    let window = ProfileTimeWindow(duration: 600_000)
      .scaled(by: 6, from: 0.5, to: 0.5, duration: 600_000)
    #expect(line.paths(in: window, plotWidth: 300) == line.paths)
  }

  @Test func anEmptyAxisDrawsItsSamples() throws {
    let built = chart(
      try profile(duration: 0, depth: Series(times: [0, 0], values: [1000, 1000])))
    let line = try #require(built.layout(hiding: []).plotted(.depth))
    #expect(line.paths(in: ProfileTimeWindow(duration: 0), plotWidth: 300) == line.paths)
  }

  @Test func aRunOutsideTheWindowIsNotDrawn() throws {
    let times = [0, 10_000, 20_000, 500_000, 510_000, 520_000]
    let built = chart(
      try profile(
        duration: 520_000, depth: Series(times: times, values: times.map { _ in 1000 })))
    let line = try #require(built.layout(hiding: []).plotted(.depth))
    #expect(line.paths.count == 2)
    let window = ProfileTimeWindow(duration: 520_000)
      .scaled(by: 8, from: 1, to: 1, duration: 520_000)
    #expect(line.paths(in: window, plotWidth: 300).count == 1)
  }

  @Test func timeTicksFollowTheWindow() throws {
    let built = chart(
      try profile(duration: 3_600_000, depth: Series(times: [0, 3_600_000], values: [0, 0])))
    let zoomed = ProfileTimeWindow(duration: built.duration)
      .scaled(by: 60, from: 0.5, to: 0.5, duration: built.duration)
    #expect(
      built.timeTicks(plotWidth: 600, window: zoomed).map(\.text) == [
        "29:30", "29:40", "29:50", "30:00", "30:10", "30:20", "30:30",
      ])
  }

  @Test func theSummarySaysWhatIsShown() throws {
    let built = chart(
      try profile(
        duration: 600_000,
        depth: Series(times: [0, 300_000, 600_000], values: [0, 1830, 0]),
        temperature: Series(times: [0, 300_000, 600_000], values: [2160, 2100, 2150]),
        events: [marker(5_000, "gas_switch", gas: 0)]))
    let layout = built.layout(hiding: [.temperature])
    #expect(
      layout.summary()
        == "Dive profile over 10min, maximum depth 18.3 meters, markers: Dive started at 0min.")
  }

  // MARK: Several computers on one axis

  /// A Perdix 3 from the start with depth, temperature, one cylinder and a marker; a Suunto
  /// Ocean 20 s later with depth, temperature, a second cylinder and a heart rate.
  private func twoComputers() throws -> ProfileChart {
    let perdix = try profile(
      duration: 60_000,
      depth: Series(times: tenSeconds, values: [0, 500, 1000, 1500, 1000, 500, 0]),
      temperature: Series(times: tenSeconds, values: [2400, 2300, 2200, 2100, 2200, 2300, 2400]),
      pressures: [
        (1, Series(times: tenSeconds, values: [2000, 1900, 1800, 1700, 1600, 1500, 1400]))
      ],
      events: [marker(30_000, "safety_stop")])
    let ocean = try profile(
      duration: 60_000,
      depth: Series(times: tenSeconds, values: [0, 1000, 2000, 3000, 2000, 1000, 0]),
      temperature: Series(times: tenSeconds, values: [2500, 2400, 2300, 2200, 2300, 2400, 2500]),
      pressures: [
        (2, Series(times: tenSeconds, values: [2000, 1950, 1900, 1850, 1800, 1750, 1700]))
      ],
      heartRate: Series(times: tenSeconds, values: [72, 80, 88, 86, 84, 78, 74]),
      events: [marker(10_000, "bookmark")])
    return ProfileChart(
      recordings: [
        ProfileRecording(computer: computer(0), start: 0, profile: perdix),
        ProfileRecording(computer: computer(1, "Suunto Ocean"), start: 20_000, profile: ocean),
      ],
      units: .metric, cylinders: [1, 2])
  }

  @Test func eachRecordingIsPlacedOnTheSharedAxis() throws {
    let built = try twoComputers()
    #expect(built.duration == 80_000)
    let depths = built.lines.filter { $0.channel == .depth }
    #expect(depths.map(\.computer) == [0, 1])
    #expect(depths[1].series.times.first == 20_000)
    #expect(depths[1].series.times.last == 80_000)
    #expect(built.events.map(\.time) == [30_000, 30_000])
    #expect(built.events.map(\.computer) == [0, 1])
  }

  @Test func linesRunAChannelAtATimeEachComputerInTurn() throws {
    #expect(
      try twoComputers().lines.map(\.id) == [
        "0/depth", "1/depth", "0/temperature", "1/temperature", "0/pressure-0", "1/pressure-0",
        "1/heart_rate",
      ])
  }

  /// Fixed over both computers, so switching one off moves nothing else.
  @Test func theDepthPlotsScalesSpanEveryComputer() throws {
    let built = try twoComputers()
    let perdixOnly = built.layout(showing: Set(built.series(of: built.computers[0].id)))
    #expect(perdixOnly.plotted(.depth)?.domain.max == 30)
    #expect(perdixOnly.plotted(.temperature)?.domain.max ?? 0 >= 25)
  }

  /// Two cylinders across two computers are named, so each reads as its own row.
  @Test func cylindersAreNamedAcrossComputers() throws {
    #expect(
      try twoComputers().lines.filter { $0.channel == .pressure }.map(\.label) == [
        "Tank pressure (tank 1)", "Tank pressure (tank 2)",
      ])
  }

  @Test func theDefaultIsThePrimarysSeriesAndWhatOnlyOthersRecorded() throws {
    let built = try twoComputers()
    let perdix = built.computers[0].id
    let ocean = built.computers[1].id
    #expect(
      built.defaultSeries == [
        ProfileSeries(computer: perdix, kind: .channel(.depth)),
        ProfileSeries(computer: perdix, kind: .channel(.temperature)),
        ProfileSeries(computer: perdix, kind: .channel(.pressure)),
        ProfileSeries(computer: perdix, kind: .markers),
        ProfileSeries(computer: ocean, kind: .channel(.heartRate)),
      ])
  }

  @Test func theGridsRowsPutTheMarkersUnderTheDepthPlotsChannels() throws {
    #expect(
      try twoComputers().seriesKinds == [
        .channel(.depth), .channel(.temperature), .channel(.pressure), .markers,
        .channel(.heartRate),
      ])
  }

  @Test func aColumnHeadingSwitchesAllOnUnlessAllAreOn() throws {
    let built = try twoComputers()
    let ocean = built.computers[1].id
    let all = Set(built.series(of: ocean))
    let opened = built.toggling(computer: ocean, in: built.defaultSeries)
    #expect(all.isSubset(of: opened))
    let closed = built.toggling(computer: ocean, in: opened)
    #expect(closed.isDisjoint(with: all))
    #expect(closed == built.defaultSeries.subtracting(all))
  }

  @Test func theReadoutTableJoinsOneLabelAcrossComputers() throws {
    let built = try twoComputers()
    let everything = Set(built.computers.flatMap { built.series(of: $0.id) })
    let table = built.layout(showing: everything).readoutTable(at: 40_000)
    #expect(table.columns.map(\.initials) == ["P3", "SO"])
    #expect(
      table.rows.map(\.label) == [
        "Depth", "Temperature", "Tank pressure (tank 1)", "Tank pressure (tank 2)", "Heart rate",
      ])
    #expect(table.rows[0].cells.map { $0?.sample?.text } == ["10.0 m", "20.0 m"])
    #expect(table.rows[2].cells.map { $0?.sample?.text } == ["160 bar", nil])
    #expect(table.rows[4].cells.map { $0?.sample?.text } == [nil, "88 bpm"])

    let defaulted = built.layout(showing: built.defaultSeries).readoutTable(at: 40_000)
    #expect(defaulted.rows.map(\.cells.count) == [2, 2, 2, 2])
  }

  @Test func everySeriesReadsWhetherShownOrNot() throws {
    let built = try twoComputers()
    let perdix = built.computers[0].id
    let ocean = built.computers[1].id
    func read(_ computer: UUID, _ kind: ProfileSeries.Kind, at: Double? = 40_000)
      -> ProfileSeriesReading?
    {
      built.reading(of: ProfileSeries(computer: computer, kind: kind), at: at, eventReach: 5_000)
    }

    #expect(
      read(ocean, .channel(.depth))
        == .values([.init(id: "1/depth", cylinder: nil, text: "20.0 m")]))
    #expect(
      read(perdix, .channel(.pressure))
        == .values([.init(id: "0/pressure-0", cylinder: "tank 1", text: "160 bar")]))
    #expect(read(perdix, .channel(.heartRate)) == nil)
    #expect(
      read(ocean, .channel(.depth), at: nil)
        == .values([.init(id: "1/depth", cylinder: nil, text: nil)]))

    // Each computer's own marker, and only in reach: both log one at 30 s on the shared axis.
    guard case .marker(let stop?) = read(perdix, .markers, at: 32_000) else {
      Issue.record("No marker in reach")
      return
    }
    #expect(stop.text == "Safety stop")
    #expect(read(ocean, .markers, at: 40_000) == .marker(nil))
  }

  @Test func aComputersTwoCylindersReadInOneCell() throws {
    let built = chart(
      try profile(
        depth: Series(times: tenSeconds, values: [0, 500, 1000, 1500, 1000, 500, 0]),
        pressures: [
          (1, Series(times: tenSeconds, values: [2000, 1900, 1800, 1700, 1600, 1500, 1400])),
          (2, Series(times: [30_000, 40_000], values: [2300, 2250])),
        ]),
      cylinders: [1, 2])
    let reading = built.reading(
      of: ProfileSeries(computer: built.computers[0].id, kind: .channel(.pressure)), at: 10_000,
      eventReach: 0)
    #expect(
      reading
        == .values([
          .init(id: "0/pressure-0", cylinder: "tank 1", text: "190 bar"),
          .init(id: "0/pressure-1", cylinder: "tank 2", text: nil),
        ]))
  }

  @Test func aMarkerNamesItsComputerOnlyBesideAnothers() throws {
    let built = try twoComputers()
    let defaulted = built.layout(showing: built.defaultSeries)
    let stop = try #require(defaulted.event(near: 30_000, within: 1))
    #expect(defaulted.markerText(stop) == "Safety stop")

    let both = built.layout(
      showing: built.defaultSeries.union([
        ProfileSeries(computer: built.computers[1].id, kind: .markers)
      ]))
    #expect(both.events.map { both.markerText($0) } == ["P3 · Safety stop", "SO · Bookmark"])
  }

  @Test func theSummaryGivesTheHeartRatesRange() throws {
    let layout = chart(try heartRateProfile()).layout(hiding: [.cns])
    #expect(
      layout.summary()
        == "Dive profile over 1min, maximum depth 30.0 meters,"
        + " heart rate 57 to 107 beats per minute.")
  }
}

extension ProfileChart {
  /// Every computer's series but the channels in `hidden`, markers included.
  fileprivate func layout(hiding hidden: Set<ProfileChannel>) -> ProfileChartLayout {
    layout(
      showing: Set(
        computers.flatMap { series(of: $0.id) }.filter {
          guard case .channel(let channel) = $0.kind else { return true }
          return !hidden.contains(channel)
        }))
  }
}
