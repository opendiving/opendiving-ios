import OpenDivingKit
import SwiftUI

/// The account's units as *Preferences* and the units sheet offer them: Metric and Imperial side
/// by side, which set every family, neither picked while the families differ, and one choice per
/// family, with `footer` under the families. Every choice waits while `isSaving`.
struct UnitChoiceSections<Footer: View>: View {
  let units: UnitPreferences
  let isSaving: Bool
  /// Off where the screen's own title already says *Units*.
  var showsHeader = true
  let chooseAll: (UnitSystem) -> Void
  let choose: (UnitFamily, UnitSystem) -> Void
  @ViewBuilder let footer: () -> Footer

  var body: some View {
    Section {
      systems
    } header: {
      if showsHeader {
        Text("Units")
      }
    }
    // A form's spacing in a list too, so the families sit as close under the toggle in both.
    .listSectionSpacing(.form)
    Section {
      ForEach(UnitFamily.allCases, id: \.self) { family in
        FamilyRow(
          family: family,
          system: Binding(get: { units[family] }, set: { choose(family, $0) }))
      }
      .disabled(isSaving)
    } footer: {
      footer()
    }
  }

  private var systems: some View {
    VStack(spacing: 6) {
      SystemToggle(shared: units.shared, isSaving: isSaving, choose: chooseAll)
      // Each under its own segment, which the control draws at equal widths.
      HStack(spacing: 0) {
        ForEach(UnitSystem.allCases, id: \.self) { system in
          Text(UnitsText.summary(system))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        }
      }
      .font(.footnote)
      .foregroundStyle(.secondary)
    }
    .listRowBackground(Color.clear)
    .listRowInsets(EdgeInsets())
  }
}

/// Metric and Imperial side by side, neither picked while the families differ.
private struct SystemToggle: View {
  let shared: UnitSystem?
  let isSaving: Bool
  let choose: (UnitSystem) -> Void

  /// The segment the finger left, ahead of `shared`, which a screen that saves first changes only
  /// once its write has started: bound to `shared` alone, the control snaps back and on again,
  /// cutting the system's slide short.
  @State private var chosen: UnitSystem?

  init(shared: UnitSystem?, isSaving: Bool, choose: @escaping (UnitSystem) -> Void) {
    self.shared = shared
    self.isSaving = isSaving
    self.choose = choose
    _chosen = State(initialValue: shared)
  }

  var body: some View {
    Picker("Units", selection: $chosen) {
      ForEach(UnitSystem.allCases, id: \.self) { system in
        Text(UnitsText.label(system)).tag(Optional(system))
      }
    }
    .pickerStyle(.segmented)
    .labelsHidden()
    .controlSize(.large)
    // Dimmed while a write is on its way, the control drops the glass of the slide that started
    // it; it ignores the finger instead.
    .allowsHitTesting(!isSaving)
    .onChange(of: shared) { _, shared in chosen = shared }
    .onChange(of: chosen) { _, chosen in
      guard let chosen, chosen != shared else { return }
      if isSaving { self.chosen = shared } else { choose(chosen) }
    }
  }
}

/// A family's row: its system in the accent, with the chevron of the app's other selects, opening a
/// menu of the two. Only the system opens it, since the menu grows out of what opens it and hides
/// that while it is up.
private struct FamilyRow: View {
  let family: UnitFamily
  @Binding var system: UnitSystem

  var body: some View {
    LabeledContent(UnitsText.label(family)) {
      Menu {
        Picker(UnitsText.label(family), selection: $system) {
          ForEach(UnitSystem.allCases, id: \.self) { system in
            Text(UnitsText.label(system, of: family)).tag(system)
          }
        }
      } label: {
        HStack(spacing: 6) {
          Text(UnitsText.label(system, of: family)).accentRow()
          Image(systemName: "chevron.up.chevron.down")
            .font(.caption)
            .foregroundStyle(.tertiary)
        }
      }
    }
  }
}

#Preview {
  @Previewable @State var units = UnitPreferences.metric.merging([.pressure: .imperial])
  List {
    UnitChoiceSections(units: units, isSaving: false) {
      units = UnitPreferences(all: $0)
    } choose: {
      units[$0] = $1
    } footer: {
      EmptyView()
    }
  }
}
