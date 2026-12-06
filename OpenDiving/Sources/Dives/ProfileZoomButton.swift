import SwiftUI

/// The full screen's zoom in or out, beside its exit: a tap zooms a step, and a press zooms on
/// until the finger lifts. Not `buttonRepeatBehavior`, which repeats the step in jumps rather than
/// zooming steadily.
struct ProfileZoomButton: View {
  let isIn: Bool
  /// Zooms a step, or with `true` starts zooming on.
  let zoom: (_ holding: Bool) -> Void
  /// Ends zooming on.
  let stop: () -> Void

  @Environment(\.isEnabled) private var isEnabled
  @GestureState private var isPressed = false
  /// Whether this press has gone on long enough to zoom on, so its lift is no tap.
  @State private var isHolding = false
  @State private var waiting: Task<Void, Never>?

  var body: some View {
    Button {
      if !isHolding { zoom(false) }
    } label: {
      Image(systemName: isIn ? "plus.magnifyingglass" : "minus.magnifyingglass")
        // Over the round button's primary, which would hide that it is off at the end of the zoom.
        .foregroundStyle(isEnabled ? .primary : .tertiary)
        .frame(
          width: MapRoundButtonStyle.glassLabelSide, height: MapRoundButtonStyle.glassLabelSide)
    }
    .mapRoundButton()
    // A press the button's own tap does not report, beside it rather than instead of it.
    .simultaneousGesture(
      LongPressGesture(minimumDuration: .infinity, maximumDistance: 44)
        .updating($isPressed) { pressing, state, _ in state = pressing }
    )
    .onChange(of: isPressed) { _, pressed in
      waiting?.cancel()
      if pressed {
        isHolding = false
        waiting = Task {
          try? await Task.sleep(for: Self.holdDelay)
          guard !Task.isCancelled else { return }
          isHolding = true
          zoom(true)
        }
      } else if isHolding {
        stop()
      }
    }
    .accessibilityLabel(isIn ? "Zoom in" : "Zoom out")
  }

  /// How long a press lasts before it zooms on rather than a step.
  private static let holdDelay = Duration.milliseconds(350)
}

#Preview {
  HStack(spacing: 8) {
    ProfileZoomButton(isIn: false, zoom: { _ in }, stop: {})
    ProfileZoomButton(isIn: true, zoom: { _ in }, stop: {})
  }
  .padding()
}
