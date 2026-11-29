import Foundation
import OpenDivingKit
import Testing

struct PickerSelectionTests {
  let ana = FormPickerRow(ref: .server(UUID()), title: "Ana Diaz")
  let ben = FormPickerRow(ref: .local(UUID()), title: "Ben Okafor")
  let cleo = FormPickerRow(ref: .server(UUID()), title: "Cleo Park", subtitle: "cleo")

  @Test func aTapMarksARowAndASecondUnmarksIt() {
    var selection = PickerSelection()
    #expect(selection.isEmpty)
    selection.toggle(ana)
    #expect(selection.contains(ana.ref))
    #expect(!selection.contains(ben.ref))
    selection.toggle(ana)
    #expect(!selection.contains(ana.ref))
    #expect(selection.isEmpty)
  }

  @Test func theRowsAreInTheOrderTappedAndKeptWhole() {
    var selection = PickerSelection()
    selection.toggle(cleo)
    selection.toggle(ana)
    selection.toggle(ben)
    selection.toggle(ana)
    selection.toggle(ana)
    #expect(selection.rows == [cleo, ben, ana])
    #expect(selection.rows[0].subtitle == "cleo")
  }

  @Test func theAddLabelCountsWhatIsMarked() {
    var selection = PickerSelection()
    selection.toggle(ana)
    #expect(selection.addLabel == "Add 1")
    selection.toggle(ben)
    selection.toggle(cleo)
    #expect(selection.addLabel == "Add 3")
    selection.toggle(ben)
    #expect(selection.addLabel == "Add 2")
  }
}
