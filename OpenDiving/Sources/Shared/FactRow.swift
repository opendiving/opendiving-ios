import SwiftUI

/// One fact as a form's `LabeledContent` draws it: the label leading, the value trailing in the
/// secondary colour, the two stacked at an accessibility text size. A wide fact, a note, stands
/// its value under the label.
struct FactRow: View {
  let label: String
  let value: String
  var isWide = false

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    Group {
      if isWide || typeSize.isAccessibilitySize {
        VStack(alignment: .leading, spacing: 4) {
          Text(label)
          valueText
        }
      } else {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
          Text(label)
          Spacer(minLength: 0)
          valueText
            .multilineTextAlignment(.trailing)
        }
      }
    }
    .accessibilityElement(children: .combine)
  }

  private var valueText: some View {
    Text(value)
      .foregroundStyle(.secondary)
      .textSelection(.enabled)
  }
}

#Preview {
  VStack(alignment: .leading, spacing: 16) {
    FactRow(label: "Policy number", value: "DAN-4471-2290")
    FactRow(label: "Notes", value: "Renewed at the counter in Dahab.", isWide: true)
  }
  .padding()
}
