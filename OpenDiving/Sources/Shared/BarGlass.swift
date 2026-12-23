import SwiftUI

/// The bars' glass in `shape`, or its material before iOS 26: drawn where a bar or one of its
/// buttons is, it stands in for it, and grown, it is the pane that opens out of it.
struct BarGlass<S: Shape>: View {
  let shape: S

  var body: some View {
    if #available(iOS 26, *) {
      Color.clear.glassEffect(.regular, in: shape)
    } else {
      shape.fill(.regularMaterial)
    }
  }
}

#Preview {
  BarGlass(shape: .capsule)
    .frame(width: 200, height: 48)
    .padding()
}
