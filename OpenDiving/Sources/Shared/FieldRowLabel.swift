import OpenDivingKit
import SwiftUI

/// A field's row where each field is edited on a page of its own, as on *Account*: the value
/// beside the field's symbol, which stands in for the field's name on screen and not to
/// VoiceOver. With no value the name stands in, in grey, as a box's placeholder does.
struct FieldRowLabel: View {
  let label: String
  let value: String?
  let icon: Icon

  var body: some View {
    Label {
      Text(value ?? label)
        .foregroundStyle(value == nil ? .secondary : .primary)
    } icon: {
      RowLabelIcon(icon: icon)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(label)
    .accessibilityValue(value ?? "Not set")
  }
}

#Preview {
  List {
    FieldRowLabel(label: "Phone number", value: "+20 100 000 0000", icon: .phone)
    FieldRowLabel(label: "Email", value: nil, icon: .mail)
  }
}
