import SwiftUI

extension View {
  /// The picture clipped to `shape` and, while `busy`, blurred and dimmed under a spinner: the old
  /// picture while the new one is on its way, the new one, sharp, once the server has it.
  func sendingPicture(_ busy: Bool, in shape: some Shape) -> some View {
    blur(radius: busy ? 8 : 0, opaque: true)
      .clipShape(shape)
      .overlay {
        if busy {
          shape
            .fill(.black.opacity(0.25))
            .overlay { BubbleSpinner(style: .white) }
            .transition(.opacity)
        }
      }
      .animation(.easeInOut(duration: 0.35), value: busy)
  }
}
