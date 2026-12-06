import Testing

@testable import OpenDivingKit

/// What the readout and the series grid make of readings for the eye and for VoiceOver.
struct ProfileReadingTextTests {
  @Test func readoutRowsGroupByTheGraphTheyAreDrawnOn() {
    func row(_ id: String, _ panel: Int?) -> ProfileReadoutTable.Row {
      ProfileReadoutTable.Row(id: id, label: id, channel: .depth, panelIndex: panel, cells: [])
    }
    let table = ProfileReadoutTable(
      columns: [], rows: [row("a", nil), row("b", nil), row("c", 0), row("d", 1), row("e", 1)])
    #expect(table.groups.map { $0.map(\.id) } == [["a", "b"], ["c"], ["d", "e"]])
  }

  @Test func aCellSpeaksEachCylindersReadingByName() {
    let reading = ProfileSeriesReading.values([
      .init(id: "0/pressure-0", cylinder: "tank 1", text: "180 bar"),
      .init(id: "0/pressure-1", cylinder: "tank 2", text: nil),
    ])
    #expect(reading.spoken == "tank 1 180 bar, tank 2 no reading")
  }

  @Test func aCellSpeaksAReadingOfOneLineAlone() {
    let reading = ProfileSeriesReading.values([.init(id: "0/depth", cylinder: nil, text: "18 m")])
    #expect(reading.spoken == "18 m")
  }

  @Test func aMarkerCellWithNoneNearSaysSo() {
    #expect(ProfileSeriesReading.marker(nil).spoken == "no marker near")
  }
}
