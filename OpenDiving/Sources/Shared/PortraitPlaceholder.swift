import SwiftUI

/// What stands in the portrait's frame while there is no portrait: a person's outline on a fill,
/// sized to the frame, which its host gives.
struct PortraitPlaceholder: View {
  /// Off under a spinner, where the outline, blurred, would stand behind it as a tile.
  var showsSymbol = true

  var body: some View {
    // A fill, not a ground: it shows on the sheet's page and on a form's grouped ground alike.
    Color(.tertiarySystemFill)
      .overlay {
        if showsSymbol {
          GeometryReader { frame in
            Image(systemName: "person.crop.square")
              .font(.system(size: frame.size.width * 0.36))
              .foregroundStyle(.secondary)
              .frame(width: frame.size.width, height: frame.size.height)
          }
        }
      }
  }
}

#Preview {
  HStack(spacing: 16) {
    PortraitPlaceholder()
      .frame(width: 96, height: 96 * 9 / 7)
    PortraitPlaceholder()
      .frame(width: 42, height: 54)
  }
  .clipShape(RoundedRectangle(cornerRadius: 8))
}
