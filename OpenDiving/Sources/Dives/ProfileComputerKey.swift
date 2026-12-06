import SwiftUI

/// The pattern a computer's lines are drawn in, as the key to which curve is whose where
/// readings stand in for the lines.
struct ProfileComputerKey: View {
  /// The computer's place among the chart's, which picks its pattern.
  let position: Int

  var body: some View {
    ProfileSeriesSwatch(kind: .channel(.depth), position: position, color: Color(.secondaryLabel))
      .frame(width: 28, height: 4)
  }
}

#Preview {
  VStack(spacing: 12) {
    ForEach(0..<3, id: \.self) { ProfileComputerKey(position: $0) }
  }
  .padding()
}
