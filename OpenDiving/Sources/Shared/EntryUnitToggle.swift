import OpenDivingKit
import SwiftUI

/// The toggle on a measured field's row, `m | ft` with the one typed in bold, which flips
/// that dimension's entry for this phone. A long press opens the account's units instead.
struct EntryUnitToggle: View {
  let measure: Measure
  let current: UnitSystem
  let onToggle: () -> Void

  @State private var choosingUnits = false
  /// The tap that ends a long press, which flips nothing.
  @State private var pressedLong = false

  var body: some View {
    Button {
      guard !pressedLong else {
        pressedLong = false
        return
      }
      onToggle()
    } label: {
      HStack(spacing: 2) {
        part(.metric)
        Text("|").foregroundStyle(.tertiary)
        part(.imperial)
      }
      .font(.footnote)
      .padding(.horizontal, 9)
      .padding(.vertical, 4)
      .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color(.separator)))
    }
    .buttonStyle(.plain)
    .simultaneousGesture(
      LongPressGesture().onEnded { _ in
        pressedLong = true
        choosingUnits = true
      }
    )
    .sensoryFeedback(.impact, trigger: choosingUnits) { _, now in now }
    .accessibilityLabel(
      "\(measure.label(.metric)) | \(measure.label(.imperial)) — switch entry to "
        + measure.word(current == .metric ? .imperial : .metric)
    )
    .accessibilityAction(named: "Units") { choosingUnits = true }
    .sheet(isPresented: $choosingUnits) {
      UnitPreferencesSheet()
    }
    // A press that ends with the sheet up may never deliver its tap.
    .onChange(of: choosingUnits) { _, open in if !open { pressedLong = false } }
  }

  private func part(_ units: UnitSystem) -> some View {
    Text(measure.label(units))
      .fontWeight(units == current ? .semibold : .regular)
      .foregroundStyle(units == current ? .primary : .secondary)
  }
}

#Preview {
  EntryUnitToggle(measure: .depth, current: .metric) {}
    .environment(Session.stub(transport: StubTransport(routes: [:])))
}
