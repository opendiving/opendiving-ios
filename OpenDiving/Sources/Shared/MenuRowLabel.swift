import OpenDivingKit
import SwiftUI

/// A row of a menu drawn as a card, as *More* and the profile's *Cards* draw theirs: its symbol,
/// its title and the chevron of the page it opens. The card is the host's.
struct MenuRowLabel: View {
  let title: String
  let icon: OpenDivingKit.Icon

  var body: some View {
    HStack(spacing: 12) {
      Image(icon)
        .foregroundStyle(.secondary)
        .frame(width: 24)
        .accessibilityHidden(true)
      Text(title)
      Spacer()
      Image(systemName: "chevron.right")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.tertiary)
        .accessibilityHidden(true)
    }
    .padding(.horizontal, 16)
    .frame(minHeight: 48)
    .contentShape(Rectangle())
  }
}

#Preview {
  MenuRowLabel(title: "Dive center check-in", icon: .clipboardList)
    .background(Color.cardFill, in: .formSection)
    .padding()
}
