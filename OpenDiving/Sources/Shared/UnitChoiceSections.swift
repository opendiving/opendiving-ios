import OpenDivingKit
import SwiftUI

/// The account's units as *Preferences* and the units sheet offer them: Metric and Imperial side
/// by side, which set every family, neither picked while the families differ, and one choice per
/// family, with `footer` under the families.
struct UnitChoiceSections<Footer: View>: View {
  let units: UnitPreferences
  let chooseAll: (UnitSystem) -> Void
  let choose: (UnitFamily, UnitSystem) -> Void
  @ViewBuilder let footer: () -> Footer

  var body: some View {
    Section {
      Picker("Units", selection: Binding(get: { units.shared }, set: { $0.map(chooseAll) })) {
        ForEach(UnitSystem.allCases, id: \.self) { system in
          Text(UnitsText.label(system)).tag(Optional(system))
        }
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .listRowBackground(Color.clear)
      .listRowInsets(EdgeInsets())
    } header: {
      Text("Units")
    } footer: {
      Text(units.shared.map(UnitsText.summary) ?? UnitsText.custom)
    }
    Section {
      ForEach(UnitFamily.allCases, id: \.self) { family in
        Picker(
          UnitsText.label(family),
          selection: Binding(get: { units[family] }, set: { choose(family, $0) })
        ) {
          ForEach(UnitSystem.allCases, id: \.self) { system in
            Text(UnitsText.label(system, of: family)).tag(system)
          }
        }
        .pickerStyle(.menu)
        .tint(Color.accentText)
      }
    } footer: {
      footer()
    }
  }
}

#Preview {
  @Previewable @State var units = UnitPreferences.metric.merging([.pressure: .imperial])
  List {
    UnitChoiceSections(units: units) {
      units = UnitPreferences(all: $0)
    } choose: {
      units[$0] = $1
    } footer: {
      Text(UnitsText.description)
    }
  }
}
