import OpenDivingKit
import SwiftUI

/// The account's units as *Preferences* and the units sheet offer them, as the web's units card
/// does: Metric and Imperial, which set every family, *Custom* while the families differ, and one
/// choice per family, with `footer` under the families.
struct UnitChoiceSections<Footer: View>: View {
  let units: UnitPreferences
  let chooseAll: (UnitSystem) -> Void
  let choose: (UnitFamily, UnitSystem) -> Void
  @ViewBuilder let footer: () -> Footer

  var body: some View {
    Section {
      ForEach(UnitSystem.allCases, id: \.self) { system in
        QuickChoiceRow(system: system, isChosen: units.shared == system) { chooseAll(system) }
      }
      if units.shared == nil {
        ChoiceRow(isChosen: true) {
          Text(UnitsText.custom)
        }
      }
    } header: {
      Text("Units")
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
    } header: {
      Text("Each measurement")
    } footer: {
      footer()
    }
  }
}

/// A quick choice: its name, the units it sets, and a check while every family is in it.
private struct QuickChoiceRow: View {
  let system: UnitSystem
  let isChosen: Bool
  let choose: () -> Void

  var body: some View {
    Button(action: choose) {
      ChoiceRow(isChosen: isChosen) {
        VStack(alignment: .leading, spacing: 2) {
          Text(UnitsText.label(system))
          Text(UnitsText.summary(system))
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
      }
    }
  }
}

/// A row of a single choice, checked while it is the one that holds.
private struct ChoiceRow<Content: View>: View {
  let isChosen: Bool
  @ViewBuilder let content: Content

  var body: some View {
    HStack {
      content.foregroundStyle(Color.primary)
      Spacer()
      if isChosen {
        Image(systemName: "checkmark")
          .foregroundStyle(Color.accentText)
          .accessibilityHidden(true)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(isChosen ? .isSelected : [])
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
