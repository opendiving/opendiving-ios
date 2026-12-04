import SwiftUI

/// Dims on a press and otherwise keeps the label's own colours, where the default style would
/// tint it as a button's: for a row that draws its own fill, which hides the list's highlight.
struct PlainRowButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.opacity(configuration.isPressed ? 0.5 : 1)
  }
}

#Preview {
  List {
    Button("Untitled draft") {}
      .buttonStyle(PlainRowButtonStyle())
  }
}
