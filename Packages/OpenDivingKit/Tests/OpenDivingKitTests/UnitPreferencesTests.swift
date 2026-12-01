import Foundation
import OpenDivingKit
import Testing

struct UnitPreferencesTests {
  private let mixed = UnitPreferences(
    depth: .imperial, pressure: .metric, volume: .imperial, weight: .metric,
    temperature: .imperial)

  @Test func everyMeasureFollowsItsFamilyAsTheWebMapsIt() {
    let families = Dictionary(uniqueKeysWithValues: Measure.allCases.map { ($0, $0.family) })
    #expect(
      families == [
        .depth: .depth, .visibility: .depth, .altitude: .depth, .precipitation: .depth,
        .pressure: .pressure, .sac: .pressure, .rmv: .volume, .gasVolume: .volume,
        .weight: .weight, .temperature: .temperature,
      ])
  }

  @Test func aFigureIsPrintedInItsOwnFamily() {
    #expect(UnitFormat.depth(30.48, mixed) == "100 ft")
    #expect(UnitFormat.pressure(200, mixed) == "200 bar")
    #expect(UnitFormat.sac(1, mixed) == UnitFormat.sac(1, .metric))
    #expect(UnitFormat.rmv(20, mixed) == UnitFormat.rmv(20, .imperial))
    #expect(UnitFormat.weight(6, mixed) == "6 kg")
    #expect(UnitFormat.temperature(24, mixed) == UnitFormat.temperature(24, .imperial))
  }

  @Test func theFamiliesAreSharedOnlyWhenAllFiveAgree() {
    #expect(UnitPreferences.metric.shared == .metric)
    #expect(UnitPreferences.imperial.shared == .imperial)
    #expect(mixed.shared == nil)
    #expect(UnitPreferences.metric.merging([.weight: .imperial]).shared == nil)
  }

  @Test func encodesEveryFamilyAndReadsAnUnknownOneAsMetric() throws {
    let sent = try JSONValue.parse(APICoding.requestEncoder().encode(mixed))
    let expected =
      #"{"depth":"imperial","pressure":"metric","volume":"imperial","weight":"metric","#
      + #""temperature":"imperial"}"#
    #expect(sent == (try JSONValue.parse(Data(expected.utf8))))
    let read = try APICoding.decoder().decode(
      UnitPreferences.self, from: Data(#"{"depth":"imperial","weight":"stone"}"#.utf8))
    #expect(read == UnitPreferences.metric.merging([.depth: .imperial]))
  }

  @Test func formSettingsKeptByABuildWithOneSystemReadAsEveryFamilyInIt() throws {
    let old = #"{"units":"imperial","dive_form_hidden_fields":["altitude"]}"#
    let settings = try APICoding.decoder().decode(AccountFormSettings.self, from: Data(old.utf8))
    #expect(settings == AccountFormSettings(units: .imperial, diveFormHiddenFields: ["altitude"]))

    let kept = AccountFormSettings(units: mixed, diveFormHiddenFields: [])
    let again = try APICoding.decoder().decode(
      AccountFormSettings.self, from: APICoding.requestEncoder().encode(kept))
    #expect(again == kept)
  }

  @Test func anAccountKeptByABuildWithOneSystemReadsAsEveryFamilyInIt() throws {
    var json = try KitFixture.text("user")
    let start = try #require(json.range(of: #""unit_preferences""#))
    let end = try #require(json.range(of: "},", range: start.upperBound..<json.endIndex))
    json.replaceSubrange(start.lowerBound..<end.upperBound, with: #""units": "imperial","#)
    let user = try APICoding.decoder().decode(UserRead.self, from: Data(json.utf8))
    #expect(user.unitPreferences == .imperial)
  }

  @Test func anEntryDimensionWithNoOverrideIsTypedInItsFamily() {
    var entry = EntryUnits()
    #expect(entry.units(.depth, account: mixed) == .imperial)
    #expect(entry.units(.pressure, account: mixed) == .metric)
    entry.toggle(.pressure, account: mixed)
    #expect(entry.units(.pressure, account: mixed) == .imperial)
    #expect(entry.units(.weight, account: mixed) == .metric)
    entry.toggle(.depth, account: mixed)
    #expect(entry.units(.visibility, account: mixed) == .metric)
  }
}
